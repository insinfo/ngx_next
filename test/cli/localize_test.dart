// `ngx build --localize`: the i18n options of ngx.json, the data of the
// locales, and the application compiled for each one.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/localize.dart';
import 'package:ngx_next/src/cli/paths.dart' show joinPath, normalizePath;
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/cli/serve/processes.dart';
import 'package:ngx_next/src/localize/tools/diagnostics.dart' show DiagnosticHandlingStrategy;
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';
import 'serve_test_utils.dart';

void main() {
  late Directory dir;
  late String root;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ngx_localize_');
    root = normalizePath(dir.path);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, String text) => File(joinPath(root, path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('loadI18nSettings', () {
    I18nSettings load(Map<String, Object?> json, [List<String> configurations = const []]) {
      write('ngx.json', jsonEncode(json));
      return loadI18nSettings(root, configurations: configurations);
    }

    test('has the defaults of the Angular CLI', () {
      final i18n = load({});
      expect(i18n.defined, isFalse);
      expect('${i18n.sourceLocale}', 'en-US');
      expect(i18n.localize, isEmpty);
      expect(i18n.missingTranslation, isNull);
    });

    test('reads the locales and their translations', () {
      final i18n = load({
        'i18n': {
          'sourceLocale': {'code': 'pt', 'subPath': ''},
          'locales': {
            'fr': 'fr.xlf',
            'de': ['de.xlf', 'more.json'],
            'es-419': {'translation': 'es.xlf', 'subPath': 'es'},
            'it': {'baseHref': '/it/'},
          },
        },
        'localize': true,
        'i18nMissingTranslation': 'error',
        'i18nDuplicateTranslation': 'ignore',
      });
      expect(i18n.localize, const [
        LocaleOutput('pt', subPath: ''),
        LocaleOutput('fr'),
        LocaleOutput('de'),
        LocaleOutput('es-419', subPath: 'es'),
        LocaleOutput('it'),
      ]);
      expect(i18n.translationsOf(i18n.localize), {
        'fr': ['fr.xlf'],
        'de': ['de.xlf', 'more.json'],
        'es-419': ['es.xlf'],
      });
      expect(i18n.missingTranslation, DiagnosticHandlingStrategy.error);
      expect(i18n.duplicateTranslation, DiagnosticHandlingStrategy.ignore);
    });

    test('a configuration selects the locales', () {
      final json = {
        'i18n': {
          'locales': {'fr': 'fr.xlf', 'de': 'de.xlf'},
        },
        'configurations': {
          'fr': {
            'localize': ['fr'],
          },
        },
      };
      expect(load(json).localize, isEmpty);
      expect(load(json, ['fr']).localize, const [LocaleOutput('fr')]);
    });

    for (final (name, json, message) in [
      ('a source locale with translations', {'i18n': {'sourceLocale': 'fr', 'locales': {'fr': 'a'}}}, 'cannot both be the source locale'),
      ('two locales in a folder', {'i18n': {'locales': {'fr': {'subPath': 'x'}, 'de': {'subPath': 'x'}}}}, 'the same subPath'),
      ('a folder outside', {'i18n': {'locales': {'fr': {'subPath': '../x'}}}}, 'i18n.locales.fr.subPath'),
      ('an invalid locale', {'i18n': {'sourceLocale': "fr';"}}, 'invalid locale'),
      ('subPath and baseHref', {'i18n': {'locales': {'fr': {'subPath': 'x', 'baseHref': '/'}}}}, 'cannot have both'),
      ('a translation', {'i18n': {'locales': {'fr': 1}}}, 'a path or an array of paths'),
      ('an unknown option', {'i18n': {'locale': 'fr'}}, 'unknown option "i18n.locale"'),
      ('an undefined locale', {'localize': ['fr']}, 'is not defined'),
      ('localize', {'localize': 'fr'}, '"localize" must be'),
      ('a strategy', {'i18nMissingTranslation': 'x'}, 'i18nMissingTranslation'),
    ]) {
      test('rejects $name', () {
        expect(() => load(json), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message))));
      });
    }
  });

  test('finds the data of a locale, or of a less specific one', () {
    String? find(String locale) => switch (findLocaleLibrary(locale, 'lib/locales')) {
          null => null,
          final l => '${l.locale} ${l.file} ${l.data} ${l.extra}',
        };
    expect(find('fr'), 'fr fr.dart localeFr localeFrExtra');
    expect(find('pt-BR'), 'pt pt.dart localePt localePtExtra');
    expect(find('zh-Hant-HK'), 'zh-Hant-HK zh_hant_hk.dart localeZhHantHK localeZhHantHKExtra');
    expect(find('en-US'), 'en en.dart localeEn localeEnExtra');
    expect(find('xx-YY'), isNull);
  });

  test('every locale library has the data of its locale', () {
    final files = Directory('lib/locales').listSync().whereType<File>().toList();
    expect(files.length, greaterThan(700));
    for (final f in files) {
      final name = f.uri.pathSegments.last.replaceFirst('.dart', '');
      expect(findLocaleLibrary(name, 'lib/locales')!.locale.toLowerCase().replaceAll('-', '_'), name);
    }
  });

  group('an application', () {
    final warnings = <String>[];

    setUp(() {
      warnings.clear();
      dir.deleteSync();
      dir = setUpPackage(const {});
      root = normalizePath(dir.path);
    });

    Future<ProcessResult> run(String locale, String main) {
      write('web/main.dart', main);
      final entry = writeLocaleEntry(root, 'web/main.dart', locale, onWarning: warnings.add);
      return Process.run(Platform.resolvedExecutable, ['-Dngx.locale=$locale', entry],
          workingDirectory: root, stdoutEncoding: utf8, stderrEncoding: utf8);
    }

    const format = "print(formatDate(DateTime(2026, 3, 5, 22), 'EEEE d MMMM, BBBB', getGlobalLocale(), null));";
    const imports = "import 'package:ngx_next/src/common/i18n/format_date.dart';\n"
        "import 'package:ngx_next/src/common/i18n/locale_data.dart';\n";

    test('has the data of its locale registered', () async {
      final r = await run('fr', '${imports}void main() { $format }\n');
      expect('${r.stdout}'.trim(), 'jeudi 5 mars, du soir', reason: '${r.stderr}');
      expect(warnings, isEmpty);
    });

    test('has the data of a less specific locale, with a warning', () async {
      final r = await run('pt-BR', '${imports}Future<void> main(List<String> args) async { $format }\n');
      expect('${r.stdout}'.trim(), 'quinta-feira 5 março, da noite', reason: '${r.stderr}');
      expect(warnings, ["Locale data for 'pt-BR' cannot be found. Using locale data for 'pt'."]);
    });

    test('runs without locale data, with a warning', () async {
      final r = await run('xx', "void main() => print('runs');\n");
      expect('${r.stdout}'.trim(), 'runs', reason: '${r.stderr}');
      expect(warnings, ["Locale data for 'xx' cannot be found. No locale data will be included for this locale."]);
    });

    test('ngx build --localize compiles it for the locales of ngx.json', () async {
      write('pubspec.yaml', 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n');
      write('lib/app.dart', """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-root', template: '<h1 i18n="@@hello">Olá</h1>')
class App {}
""");
      write('web/main.dart', """
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/browser.dart';

void main() => bootstrapApplication(AppNgDef);
""");
      write('fr.json', jsonEncode({'locale': 'fr', 'translations': {'hello': 'Bonjour'}}));
      write(
          'ngx.json',
          jsonEncode({
            'i18n': {
              'sourceLocale': {'code': 'pt', 'subPath': ''},
              'locales': {
                'fr': {'translation': 'fr.json', 'subPath': 'francais'},
              },
            },
          }));
      final r = await Process.run(
          Platform.resolvedExecutable, ['run', 'bin/ngx.dart', 'build', '--root', root, '--localize', 'web/main.dart']);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final source = File(joinPath(root, 'build/i18n/main.js')).readAsStringSync();
      final french = File(joinPath(root, 'build/i18n/francais/main.js')).readAsStringSync();
      expect(french, contains('Bonjour'));
      expect(french, contains('mercredi'));
      expect(french, isNot(contains('quarta-feira')));
      expect(source, isNot(contains('Bonjour')));
      expect(source, contains('quarta-feira'));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('ngx serve serves one locale, and its translations as they change', () async {
      write('pubspec.yaml', 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n');
      write('lib/app.dart', """
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  imports: [DatePipe],
  template: '<h1 i18n="@@hello">Hello</h1><p>{{ date | date: "EEEE" }} {{ name }}</p>',
)
class App {
  final date = DateTime(2026, 3, 5);
  final name = const String.fromEnvironment('name');
}
""");
      write('web/main.dart', """
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/browser.dart';

void main() => bootstrapApplication(AppNgDef);
""");
      write('web/index.html', '<html><head></head><body><app-root></app-root></body></html>');
      write('bin/server.dart', """
import 'dart:io';

import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/server.dart';

Future<void> main() async {
  final server = await HttpServer.bind(Platform.environment['HOST']!, int.parse(Platform.environment['PORT']!));
  final document = File('web/index.html').readAsStringSync();
  await for (final request in server) {
    request.response.headers.contentType = ContentType.html;
    request.response.write(await renderApplication(AppNgDef,
        document: document, url: 'http://localhost/', allowedHosts: const ['localhost']));
    await request.response.close();
  }
}
""");
      void translate(String text) => write('i18n/fr.json', jsonEncode({'locale': 'fr', 'translations': {'hello': text}}));
      translate('Bonjour');
      write(
          'ngx.json',
          jsonEncode({
            'i18n': {
              'locales': {'fr': 'i18n/fr.json'},
            },
            'localize': ['fr'],
          }));
      final process = await Process.start(Platform.resolvedExecutable, [
        'run', 'bin/ngx.dart', 'serve', '--root', root, '--port', '0', '--host', '127.0.0.1', //
        '--ssr', 'bin/server.dart', '-Dname=defined',
      ]);
      addTearDown(() => killProcessTree(process));
      final output = StringBuffer();
      process.stderr.transform(utf8.decoder).listen(output.write);
      process.stdout.transform(utf8.decoder).listen(output.write);
      final running = RegExp(r'running at (http://\S+)');
      await eventually(() => running.hasMatch('$output'), timeout: const Duration(seconds: 60));
      final url = Uri.parse(running.firstMatch('$output')![1]!);

      Future<String> page() async => (await httpGet(url, headers: htmlAccept)).body;
      final body = await page();
      expect(body, contains('<h1>Bonjour</h1>'), reason: '$output');
      expect(body, contains('<p>jeudi defined</p>'));
      final module = await httpGet(url.resolve('/__ngx/ddc/.dart_tool/ngx/localize/fr/web/main.dart.js'));
      expect(module.body, contains('registerLocaleData'));
      expect((await httpGet(url.resolve('/main.dart.js'))).body, contains('.dart_tool/ngx/localize/fr/web/main.dart'));

      translate('Salut');
      final end = DateTime.now().add(const Duration(seconds: 30));
      while (!(await page()).contains('<h1>Salut</h1>')) {
        if (DateTime.now().isAfter(end)) fail('The page has the old translation.\n$output');
      }
      write('i18n/fr.json', jsonEncode({'locale': 'fr', 'translations': <String, Object?>{}}));
      await eventually(() => '$output'.contains('No translation found for "hello"'), timeout: const Duration(seconds: 30));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
