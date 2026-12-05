// End-to-end tests of `ngx extract-i18n` (lib/src/cli/extract_i18n.dart) on a temporary package.

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/extract_i18n.dart';
import 'package:ngx_next/src/localize/tools/diagnostics.dart';
import 'package:test/test.dart';

const String _inlineComponent = """
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-hello',
  template: '''
<h1 i18n="site header|An introduction header@@introductionHeader">Hello i18n!</h1>
<p i18n="@@greeting">Hello <b>{{ name }}</b>!</p>
<img [src]="logo" i18n-title title="Angular logo" alt="logo">
<span i18n>Updated {minutes, plural, =0 {just now} =1 {one minute ago} other {{{minutes}} minutes ago}}</span>
''',
)
class HelloComponent {
  String name = 'world';
  String logo = '';
  int minutes = 0;
}
""";

const String _externalComponent = """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-list', templateUrl: 'list.html')
class ListComponent {}
""";

const String _externalTemplate = '<ul>\n  <li i18n>First item</li>\n  <li i18n>Hello i18n!</li>\n</ul>\n';

Directory _setUpPackage() {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_i18n_');
  File('${tmp.path}/lib/hello.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync(_inlineComponent);
  File('${tmp.path}/lib/list/list.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync(_externalComponent);
  File('${tmp.path}/lib/list/list.html').writeAsStringSync(_externalTemplate);
  final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync())
      as Map<String, Object?>;
  final configDir = Uri.directory('${root.path}/.dart_tool/');
  final packages = <Map<String, Object?>>[];
  for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>()) {
    packages.add({...p, 'rootUri': configDir.resolve(p['rootUri']! as String).toString()});
  }
  packages.add({'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'});
  File('${tmp.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
  return tmp;
}

void main() {
  late Directory dir;
  setUpAll(() => dir = _setUpPackage());
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('extracts all the messages of inline and external templates', () {
    final result = runExtractI18n(dir.path, format: 'json', write: false);
    expect(result.templateCount, 2);
    final json = jsonDecode(result.content) as Map<String, Object?>;
    expect(json['locale'], 'en-US');
    final translations = json['translations']! as Map<String, Object?>;
    expect(translations['introductionHeader'], 'Hello i18n!');
    expect(translations['greeting'], r'Hello {$START_BOLD_TEXT}{$INTERPOLATION}{$CLOSE_BOLD_TEXT}!');
    expect(translations.values, contains('Angular logo'));
    expect(translations.values, contains('First item'));
    expect(translations.values, contains(r'Updated {$ICU}'));
    expect(
      translations.values,
      contains('{VAR_PLURAL, plural, =0 {just now} =1 {one minute ago} '
          'other {{INTERPOLATION} minutes ago}}'),
    );
    // "Hello i18n!" of list.html has no custom id: it is a distinct message.
    expect(translations.values.where((v) => v == 'Hello i18n!'), hasLength(2));
  });

  test('writes XLIFF 1.2 with legacy ids, locations and notes', () {
    final result = runExtractI18n(dir.path, outFile: 'src/locale/messages.xlf');
    expect(result.outputPath, endsWith('src/locale/messages.xlf'));
    final xlf = File(result.outputPath).readAsStringSync();
    expect(xlf, startsWith('<?xml version="1.0" encoding="UTF-8" ?>\n'
        '<xliff version="1.2" xmlns="urn:oasis:names:tc:xliff:document:1.2">\n'
        '  <file source-language="en-US" datatype="plaintext" original="ng2.template">\n'
        '    <body>\n'));
    expect(xlf, contains('''
      <trans-unit id="introductionHeader" datatype="html">
        <source>Hello i18n!</source>
        <context-group purpose="location">
          <context context-type="sourcefile">lib/hello.dart</context>
          <context context-type="linenumber">6</context>
        </context-group>
        <note priority="1" from="description">An introduction header</note>
        <note priority="1" from="meaning">site header</note>
      </trans-unit>'''));
    expect(
      xlf,
      contains('<source>Hello <x id="START_BOLD_TEXT" ctype="x-b" equiv-text="&lt;b&gt;"/>'
          '<x id="INTERPOLATION" equiv-text="{{ name }}"/>'
          '<x id="CLOSE_BOLD_TEXT" ctype="x-b" equiv-text="&lt;/b&gt;"/>!</source>'),
    );
    expect(xlf, contains('<context context-type="sourcefile">lib/list/list.html</context>'));
    // Template messages without custom id use their 40 chars legacy (sha1) id.
    expect(RegExp(r'<trans-unit id="[0-9a-f]{40}"').hasMatch(xlf), isTrue);
  });

  test('can use the \$localize ids instead of the legacy ids', () {
    final result = runExtractI18n(dir.path, write: false, useLegacyIds: false);
    expect(RegExp(r'<trans-unit id="[0-9a-f]{40}"').hasMatch(result.content), isFalse);
    expect(RegExp(r'<trans-unit id="\d+"').hasMatch(result.content), isTrue);
  });

  test('supports xlf2, xmb, arb and legacy-migrate', () {
    expect(runExtractI18n(dir.path, format: 'xlf2', write: false).content,
        contains('<xliff version="2.0" xmlns="urn:oasis:names:tc:xliff:document:2.0" srcLang="en-US">'));
    expect(runExtractI18n(dir.path, format: 'xmb', write: false).content,
        contains('<messagebundle handler="angular">'));
    expect(runExtractI18n(dir.path, format: 'arb', write: false).content,
        contains('"@@locale": "en-US"'));
    final migrate = runExtractI18n(dir.path, format: 'legacy-migrate', write: false);
    final mapping = jsonDecode(migrate.content) as Map<String, Object?>;
    expect(mapping.keys.every((k) => RegExp(r'^[0-9a-f]{40}$|^\d+$').hasMatch(k)), isTrue);
  });

  test('rejects unknown formats', () {
    expect(() => runExtractI18n(dir.path, format: 'po', write: false),
        throwsA(isA<ExtractI18nException>()));
  });

  test('reports duplicate messages according to the strategy', () {
    final dup = Directory.systemTemp.createTempSync('ngx_i18n_dup_');
    try {
      for (final e in dir.listSync(recursive: true).whereType<File>()) {
        final rel = e.path.substring(dir.path.length + 1);
        File('${dup.path}/$rel')
          ..createSync(recursive: true)
          ..writeAsStringSync(e.readAsStringSync());
      }
      File('${dup.path}/lib/dup.dart').writeAsStringSync("""
import 'package:ngx_next/core.dart';

@Component(selector: 'app-dup', template: '<p i18n="@@greeting">Bye</p>')
class DupComponent {}
""");
      final warn = runExtractI18n(dup.path, write: false);
      expect(warn.diagnostics.messages.single.message, startsWith('Duplicate messages with id "greeting"'));
      expect(
        () => runExtractI18n(dup.path,
            write: false, duplicateMessageHandling: DiagnosticHandlingStrategy.error),
        throwsA(isA<ExtractI18nException>()),
      );
    } finally {
      dup.deleteSync(recursive: true);
    }
  });

  test('command line entry point', () {
    final out = _CollectingSink();
    final err = _CollectingSink();
    final code = extractI18nMain(
      ['--format=json', '--output-path', 'i18n', '--locale', 'fr', dir.path],
      out: out,
      err: err,
    );
    expect(code, 0, reason: err.text);
    final file = File('${dir.path}/i18n/messages.json');
    expect((jsonDecode(file.readAsStringSync()) as Map<String, Object?>)['locale'], 'fr');
    expect(out.text, contains('extracted'));
    expect(extractI18nMain(['--bogus'], out: out, err: err), 64);
  });
}

class _CollectingSink implements IOSink {
  final StringBuffer _buffer = StringBuffer();
  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  void write(Object? object) => _buffer.write(object);
  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);
  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<List<int>> stream) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> get done async {}
  @override
  Future<void> flush() async {}
}
