@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/cli/paths.dart' show toPosixPath;
import 'package:ngx_next/src/compiler/codegen/view_generator.dart';
import 'package:ngx_next/src/compiler/ngx/compiler.dart';
import 'package:ngx_next/src/compiler/ngx/program.dart';
import 'package:ngx_next/src/compiler/ngx/source_spans.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

/// Compiles every library of the package at [root]; generated path → file.
Map<String, GeneratedFile> compileAll(Directory root, {bool spans = true, List<String>? diagnostics}) {
  diagnostics ??= [];
  final program = Program(PackageResolver.load(root));
  final compiler = NgxCompiler(program, ViewGenerator(program, recordSourceSpans: spans));
  final out = <String, GeneratedFile>{};
  for (final f in Program.discoverSources(root)) {
    final lib = program.load(f.absolute.uri);
    if (lib == null) continue;
    final result = CompileResult();
    final file = compiler.compileLibrary(lib, result);
    diagnostics.addAll(result.diagnostics.map((d) => '$d'));
    if (file != null) out[file.path] = file;
  }
  return out;
}

/// 1-based line and column of [offset] in [text].
(int, int) lineColumn(String text, int offset) {
  final before = text.substring(0, offset);
  final line = '\n'.allMatches(before).length + 1;
  return (line, offset - (before.lastIndexOf('\n') + 1) + 1);
}

/// The template location of the first occurrence of [needle] in the
/// generated [file] (at [delta] code units into it).
TemplateLocation? locate(GeneratedFile file, String needle, {int delta = 0}) {
  final i = file.content.indexOf(needle);
  expect(i, greaterThanOrEqualTo(0), reason: '"$needle" not generated:\n${file.content}');
  final (l, c) = lineColumn(file.content, i + delta);
  return file.sourceMap!.lookup(l, c);
}

/// `line:column` of the first occurrence of [needle] in [text].
String at(String text, String needle, {int delta = 0}) {
  final i = text.indexOf(needle);
  expect(i, greaterThanOrEqualTo(0), reason: '"$needle" not in the source');
  final (l, c) = lineColumn(text, i + delta);
  return '$l:$c';
}

void main() {
  group('SourceSpanRecorder', () {
    SourceSpanTarget target(int start, int end) => SourceSpanTarget('/t.html', start, end, 'ab\ncdef\ngh');

    test('strips the markers and maps nested spans to the innermost', () {
      final r = SourceSpanRecorder();
      final inner = r.wrap('x', target(3, 4));
      final outer = r.wrap('f($inner, y)', target(0, 7));
      final s = r.strip('// head\nfinal v = $outer;\n');
      expect(s.code, '// head\nfinal v = f(x, y);\n');
      // `f` → outer span (line 1, column 1 of the template).
      expect(s.map.lookup(2, 11).toString(), '/t.html:1:1');
      // `x` → inner span (offset 3: line 2, column 1).
      expect(s.map.lookup(2, 13).toString(), '/t.html:2:1');
      // `y` → outer again; `;` → none.
      expect(s.map.lookup(2, 16).toString(), '/t.html:1:1');
      expect(s.map.lookup(2, 18), isNull);
      expect(s.map.lookup(1, 1), isNull);
    });

    test('keeps control characters that are not markers', () {
      final r = SourceSpanRecorder();
      final code = r.wrap('a', target(0, 1));
      final text = "import '\x01x\x03';\n$code\x039\x04";
      final s = r.strip(text);
      expect(s.code, "import '\x01x\x03';\na\x039\x04");
      expect(s.map.length, 1);
    });

    test('spans over several lines', () {
      final r = SourceSpanRecorder();
      final s = r.strip('${r.wrap('{\n  a;\n}', target(3, 7))}\n');
      expect(s.map.lookup(2, 3)!.line, 2);
      expect(s.map.lookup(3, 1)!.endColumn, 5);
    });

    test('round-trips through the binary form', () {
      final r = SourceSpanRecorder();
      final s = r.strip('v = ${r.wrap('x', target(3, 4))};');
      final bytes = s.map.encode(fingerprint: 'abc', relativize: (p) => p.substring(1));
      final map = GeneratedSourceMap.decode(bytes)!;
      expect(map.fingerprint, 'abc');
      expect(map.sources, ['t.html']);
      expect(map.lookup(1, 5).toString(), 't.html:2:1');
      // Not a map, another version, truncated, trailing bytes: null.
      expect(GeneratedSourceMap.decode(Uint8List.fromList(utf8.encode('nope'))), isNull);
      expect(GeneratedSourceMap.decode(Uint8List.fromList([...bytes.take(4), 1, ...bytes.skip(5)])), isNull);
      for (var n = 0; n < bytes.length; n++) {
        expect(GeneratedSourceMap.decode(Uint8List.sublistView(bytes, 0, n)), isNull, reason: 'truncated at $n');
      }
      expect(GeneratedSourceMap.decode(Uint8List.fromList([...bytes, 0])), isNull);
    });

    test('the binary form keeps every span (deltas of any sign, several files)', () {
      // Spans whose template locations go back and forth, over two files,
      // nested and on several lines, with large numbers.
      final spans = <int>[
        1, 1, 1, 9, 0, 40, 7, 40, 9, //
        1, 3, 1, 4, 1, 2, 5, 2, 6,
        1, 3, 4, 2, 0, 1, 1, 3, 1,
        2, 200, 2, 300, 1, 100000, 3000, 100001, 1,
        70000, 1, 70002, 1, 0, 1, 1, 1, 1,
      ];
      final map = GeneratedSourceMap(['lib/a.dart', 'lib/b.html'], spans);
      final decoded = GeneratedSourceMap.decode(map.encode(fingerprint: 'f\u00e9'))!;
      expect(decoded.spans, spans);
      expect(decoded.sources, map.sources);
      expect(decoded.fingerprint, 'f\u00e9');
    });
  });

  group('generated code', () {
    late Directory root;
    late Map<String, GeneratedFile> files;
    late String source;
    late String html;
    setUpAll(() {
      source = r'''
import 'package:ngx_next/core.dart';

class Item {
  Item(this.id, this.name);
  final int id;
  final String name;
}

@Pipe('cut')
class CutPipe {
  String transform(String value, int length) => value.substring(0, length);
}

@Component(selector: 'child-cmp', template: '<p>{{ title }}</p>')
class ChildCmp {
  @Input()
  String title = '';
  final picked = output<Item>();
}

@Component(selector: 'sig-cmp', template: '<p>{{ label() }}</p>')
class SigCmp {
  final label = input('');
}

@Component(
  selector: 'app-cmp',
  imports: [ChildCmp, SigCmp, CutPipe],
  template: """
<p title="\x41\$b">{{ \$any(name) }} {{ name | cut:'x' }}</p>
<child-cmp [title]="42" (picked)="search(\$event)"></child-cmp><sig-cmp [label]="7"></sig-cmp><button (click)="toggle(1)">{{ status() }}</button>""",
)
class AppCmp {
  String name = 'n';
  void search(String value) {}
  void toggle() {}
  void status() {}
}

@Component(selector: 'url-cmp', templateUrl: 'url_cmp.html')
class UrlCmp {
  final items = <Item>[];
}
''';
      html = '<ul>\n  @for (item of items; track item.id) {\n    <li>{{ item.missing }}</li>\n  }\n</ul>\n';
      root = setUpPackage({'lib/app.dart': source, 'lib/url_cmp.html': html});
      final diagnostics = <String>[];
      files = compileAll(root, diagnostics: diagnostics);
      expect(diagnostics, isEmpty);
    });
    tearDownAll(() => root.deleteSync(recursive: true));

    GeneratedFile app() => files.values.single;

    test('expressions map into the inline template, escapes included', () {
      final file = app();
      final dart = '${root.resolveSymbolicLinksSync()}/lib/app.dart';
      // The `cut` pipe argument: Dart reports a wrong argument type at it.
      final arg = locate(file, "'x')")!;
      expect(toPosixPath(arg.path), endsWith('lib/app.dart'));
      expect('${arg.line}:${arg.column}', at(source, "'x'"));
      // `$event` (written `\$event` in the literal).
      final event = locate(file, r'ctx.search($event)', delta: 'ctx.search('.length)!;
      expect('${event.line}:${event.column}', at(source, r'\$event)"'));
      expect('${event.endLine}:${event.endColumn}', at(source, r'\$event)"', delta: r'\$event'.length));
      // A member Dart may reject is mapped at its name.
      final status = locate(file, 'status()', delta: 0)!;
      expect('${status.line}:${status.column}', at(source, 'status() }}'));
      // The call with a wrong argument count: the call, in its listener.
      final toggle = locate(file, 'ctx.toggle(1)', delta: 'ctx.toggle'.length)!;
      expect('${toggle.line}:${toggle.column}', at(source, 'toggle(1)'));
      // `$any(name)`: the literal escape maps to its source.
      final any = locate(file, 'ctx.name as dynamic', delta: 'ctx.'.length)!;
      expect('${any.line}:${any.column}', at(source, 'name) }}'));
      expect(File(dart).existsSync(), isTrue);
    });

    test('input assignments map to their binding', () {
      final file = app();
      final assign = locate(file, '.instance.title = ')!;
      expect('${assign.line}:${assign.column}', at(source, '[title]="42"'));
      // A signal input, written through `applyValueUntracked`.
      final signal = locate(file, '.label.applyValueUntracked(')!;
      expect('${signal.line}:${signal.column}', at(source, '[label]="7"'));
    });

    test('external templates map into their file', () {
      final file = app();
      final read = locate(file, '.missing)', delta: 1)!;
      expect(toPosixPath(read.path), endsWith('lib/url_cmp.html'));
      expect('${read.line}:${read.column}', at(html, 'missing'));
    });

    test('other code of a view maps to the component class', () {
      final file = app();
      final view = locate(file, 'class _AppCmpView')!;
      expect('${view.line}:${view.column}', at(source, 'AppCmp {'));
      // Outside of the views (definitions, factories): no span.
      expect(locate(file, 'AppCmpNgDef = '), isNull);
    });
  });

  test('AngularDart templates map too', () {
    const source = r'''
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'legacy-cmp', template: '<p (click)="toggle(1)">{{ \$pipe.uppercase(name) }}</p>', pipes: [UpperCasePipe])
class LegacyCmp {
  String name = 'n';
  void toggle() {}
}
''';
    final root = setUpPackage({'lib/legacy.dart': source});
    try {
      final diagnostics = <String>[];
      final file = compileAll(root, diagnostics: diagnostics).values.single;
      expect(diagnostics, isEmpty);
      final toggle = locate(file, 'ctx.toggle(1)', delta: 'ctx.toggle'.length)!;
      expect(toPosixPath(toggle.path), endsWith('lib/legacy.dart'));
      expect('${toggle.line}:${toggle.column}', at(source, 'toggle(1)'));
      final name = locate(file, 'ctx.name', delta: 'ctx.'.length)!;
      expect('${name.line}:${name.column}', at(source, 'name) }}'));
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  test('host bindings map to the expressions of `host:`', () {
    const source = r'''
import 'package:ngx_next/core.dart';

@Directive(selector: '[dir]', host: {'[title]': '"\$" + name', '(click)': 'toggle(1)'})
class Dir {
  String name = 'n';
  void toggle(String value) {}

  @HostBinding('id')
  String get id => name;
}
''';
    final root = setUpPackage({'lib/dir.dart': source});
    try {
      final diagnostics = <String>[];
      final file = compileAll(root, diagnostics: diagnostics).values.single;
      expect(diagnostics, isEmpty);
      String location(String needle, {int delta = 0}) {
        final found = locate(file, needle, delta: delta)!;
        expect(toPosixPath(found.path), endsWith('lib/dir.dart'));
        return '${found.line}:${found.column}';
      }

      expect(location('instance.name', delta: 'instance.'.length), at(source, 'name\','));
      expect(location('instance.toggle(1)', delta: 'instance.toggle('.length), at(source, "1)'"));
      expect(location('instance.id', delta: 'instance.'.length), at(source, '@HostBinding'));
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  test('template compiler errors are located through the escapes of the literal', () {
    const source = r'''
import 'package:ngx_next/core.dart';

@Component(selector: 'esc-cmp', template: """
<p (click)="go(\$event)" title="\u00e9\t"></p><x-missing></x-missing>
""")
class EscCmp {
  void go(Object e) {}
}
''';
    final root = setUpPackage({'lib/esc.dart': source});
    try {
      final diagnostics = <String>[];
      compileAll(root, diagnostics: diagnostics);
      final error = diagnostics.singleWhere((d) => d.contains('NG8001'));
      expect(toPosixPath(error), contains('lib/esc.dart:${at(source, '<x-missing>')}:'));
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  test('recording spans does not change the generated code', () {
    // Every e2e fixture and the framework's own libraries.
    final dirs = [
      for (final d in Directory('test/compiler/e2e').listSync().whereType<Directory>())
        if (d.path.split(Platform.pathSeparator).last.startsWith('fixture')) d.path.split(Platform.pathSeparator).last,
    ];
    var compared = 0;
    for (final name in dirs) {
      final root = setUpFixture(name);
      try {
        final withSpans = compileAll(root);
        final without = compileAll(root, spans: false);
        expect(withSpans.keys, unorderedEquals(without.keys), reason: name);
        for (final path in without.keys) {
          expect(withSpans[path]!.content, without[path]!.content, reason: path);
          expect(withSpans[path]!.companion, without[path]!.companion, reason: path);
          expect(without[path]!.sourceMap, isNull);
          compared++;
        }
      } finally {
        root.deleteSync(recursive: true);
      }
    }
    final own = compileAll(Directory.current);
    final ownWithout = compileAll(Directory.current, spans: false);
    for (final path in ownWithout.keys) {
      expect(own[path]!.content, ownWithout[path]!.content, reason: path);
      compared++;
    }
    expect(compared, greaterThan(20));
  });
}
