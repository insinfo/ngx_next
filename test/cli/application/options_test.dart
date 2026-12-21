@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/application/options.dart';
import 'package:ngx_next/src/cli/localize.dart' show LocaleOutput;
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late String root;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ngx_application_options');
    root = p.join(temp.path, 'app');
    Directory(p.join(root, 'web')).createSync(recursive: true);
    File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: my_app\nenvironment:\n  sdk: ^3.6.0\n');
    File(p.join(root, 'web', 'main.dart')).writeAsStringSync('void main() {}\n');
  });

  tearDown(() => temp.deleteSync(recursive: true));

  ApplicationOptions normalize(Map<String, Object?> options, [ApplicationOverrides overrides = const ApplicationOverrides()]) =>
      normalizeApplicationOptions(root, {'browser': 'web/main.dart', ...options}, overrides: overrides);

  Matcher fails(String message) => throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message)));

  test('defaults of the CLI (with ngx defaults for optimization and sourceMap)', () {
    final o = normalize({});
    expect(o.projectName, 'my_app');
    expect(o.outputBase, p.join(root, 'dist', 'my_app'));
    expect(o.browserOutput, p.join(root, 'dist', 'my_app', 'browser'));
    expect(o.outputMedia, 'media');
    expect(o.deleteOutputPath, isTrue);
    expect(o.outputHashing, OutputHashing.none);
    expect(o.extractLicenses, isTrue);
    expect(o.crossOrigin, CrossOrigin.none);
    expect(o.optimizationScripts, isFalse);
    expect(o.sourceMapScripts, isFalse);
    expect(o.index!.input, p.join(root, 'web', 'index.html'));
    expect(o.index!.output, 'index.html');
    expect(o.index!.preloadInitial, isTrue);
    expect(o.assets, isNull);
    expect(o.entryName, 'main');
    expect(o.developmentScriptUrl, 'main.dart.js');
    expect(o.effectiveOptimizationLevel, 1);
    expect(o.lang, isNull);
  });

  test('optimization and sourceMap are normalized as in the CLI', () {
    final on = normalize({'optimization': true, 'sourceMap': true});
    expect([on.optimizationScripts, on.minifyStyles, on.inlineCritical, on.inlineFonts], everyElement(isTrue));
    expect([on.sourceMapScripts, on.sourceMapStyles, on.sourcesContent], everyElement(isTrue));
    expect(on.effectiveOptimizationLevel, 4);
    final mixed = normalize({
      'optimization': {'scripts': true, 'styles': {'minify': true, 'inlineCritical': false}, 'fonts': {'inline': false}},
      'sourceMap': {'scripts': true, 'hidden': true, 'sourcesContent': false},
    });
    expect(mixed.optimizationScripts, isTrue);
    expect(mixed.minifyStyles, isTrue);
    expect(mixed.inlineCritical, isFalse);
    expect(mixed.inlineFonts, isFalse);
    expect(mixed.sourceMapScripts, isTrue);
    expect(mixed.sourceMapStyles, isFalse);
    expect(mixed.sourceMapHidden, isTrue);
    expect(mixed.sourcesContent, isFalse);
    expect(normalize({'optimization': {'styles': true}}).inlineCritical, isTrue);
    expect(normalize({'compilerOptions': {'optimizationLevel': 2}, 'optimization': true}).effectiveOptimizationLevel, 2);
  });

  test('outputPath as a string or an object', () {
    expect(normalize({'outputPath': 'out/site'}).outputBase, p.join(root, 'out', 'site'));
    final o = normalize({
      'outputPath': {'base': 'out', 'browser': '', 'media': 'assets'}
    });
    expect(o.browserOutput, p.join(root, 'out'));
    expect(o.outputMedia, 'assets');
    expect(() => normalize({'outputPath': '.'}), fails('must not be the package root'));
    expect(() => normalize({'outputPath': '..'}), fails('must not be the package root'));
    expect(() => normalize({'outputPath': {'browser': 'x'}}), fails('"outputPath.base" is required'));
    expect(() => normalize({'outputPath': {'base': 'x', 'media': ''}}), fails('"outputPath.media"'));
    expect(() => normalize({'outputPath': {'base': 'x', 'other': 1}}), fails('unknown option "outputPath.other"'));
  });

  test('the command line overrides ngx.json', () {
    final o = normalize({'outputHashing': 'media', 'baseHref': '/a/'},
        const ApplicationOverrides(outputHashing: 'all', baseHref: '/b/', deployUrl: 'https://cdn/', subresourceIntegrity: true,
            crossOrigin: 'use-credentials', extractLicenses: false, deleteOutputPath: false, outputPath: 'o', defines: {'a': '1'}));
    expect(o.outputHashing, OutputHashing.all);
    expect(o.hashBundles && o.hashMedia, isTrue);
    expect(o.baseHref, '/b/');
    expect(o.deployUrl, 'https://cdn/');
    expect(o.subresourceIntegrity, isTrue);
    expect(o.crossOrigin, CrossOrigin.useCredentials);
    expect(o.extractLicenses, isFalse);
    expect(o.deleteOutputPath, isFalse);
    expect(o.outputBase, p.join(root, 'o'));
    expect(o.defines, {'a': '1'});
    expect(normalize({'outputHashing': 'media'}).hashBundles, isFalse);
    expect(normalize({'outputHashing': 'bundles'}).hashMedia, isFalse);
  });

  test('index as a path, an object or false', () {
    expect(normalize({'index': false}).index, isNull);
    final path = normalize({'index': 'web/app.html'}).index!;
    expect(path.input, p.join(root, 'web', 'app.html'));
    expect(path.output, 'app.html');
    final object = normalize({
      'index': {'input': 'web/app.html', 'output': 'pages/main.html', 'preloadInitial': false}
    }).index!;
    // The CLI keeps the name of the file only (`path.basename`).
    expect(object.output, 'main.html');
    expect(object.preloadInitial, isFalse);
    expect(() => normalize({'index': {'input': 'a.html', 'output': '../x.html'}}), fails('within the output path'));
  });

  test('assets are normalized as normalizeAssetPatterns does', () {
    Directory(p.join(root, 'web', 'images')).createSync();
    File(p.join(root, 'web', 'favicon.ico')).writeAsStringSync('');
    Directory(p.join(root, 'public')).createSync();
    final assets = normalize({
      'assets': [
        'web/images',
        'web/favicon.ico',
        'public',
        {'glob': '**/*.txt', 'input': 'docs', 'output': '/docs', 'ignore': ['drafts']},
      ]
    }).assets!;
    // The same posix form on every platform.
    expect([for (final a in assets) (a.glob, a.input, a.output)], [
      ('**/*', 'web/images', 'images'),
      ('favicon.ico', 'web', ''),
      ('**/*', 'public', 'public'),
      ('**/*.txt', 'docs', 'docs'),
    ]);
    expect(assets.last.ignore, ['drafts']);
    expect(assets.first.inputPath(root), p.join(root, 'web', 'images'));
    expect(const AssetPattern(glob: '*', input: '', output: '').inputPath(root), root);
    expect(() => normalize({'assets': ['../outside']}), fails('must be within the package root'));
    expect(() => normalize({'assets': [{'glob': '*', 'input': 'web', 'output': '../x'}]}), fails('outside of the output path'));
  });

  test('the source locale is the lang of the page', () {
    expect(normalize({'i18n': {'sourceLocale': 'pt-BR'}}).lang, 'pt-BR');
    expect(normalize({'i18n': {'sourceLocale': {'code': 'fr', 'subPath': 'x'}}}).lang, 'fr');
    expect(normalize({'i18n': {'locales': {}}}).lang, isNull);
  });

  test('invalid values and the options not supported yet', () {
    expect(() => normalizeApplicationOptions(root, {}), fails('"browser" is required'));
    expect(() => normalize({'browser': 'web/missing.dart'}), fails('does not exist'));
    expect(() => normalize({'outputHashing': 'some'}), fails('"outputHashing" must be none, all, media or bundles'));
    expect(() => normalize({'crossOrigin': 'x'}), fails('"crossOrigin" must be none, anonymous or use-credentials'));
    expect(() => normalize({'compiler': 'tsc'}), fails('"compiler" must be dart2js or dart2wasm'));
    expect(() => normalize({'compilerOptions': {'optimizationLevel': 5}}), fails('from 0 to 4'));
    expect(() => normalize({'outputMode': 'ssr'}), fails('"outputMode" must be static or server'));
    expect(() => normalize({'ssr': 1}), fails('"ssr" must be a boolean or an object'));
    expect(() => normalize({'ssr': {'platform': 'node'}}), fails('unknown option "ssr.platform"'));
    expect(() => normalize({'serviceWorker': 1}), fails('"serviceWorker" must be false, true or the path'));
    expect(() => normalize({'security': {'autoCsp': {'other': true}}}), fails('unknown option "security.autoCsp.other"'));
  });

  test('serviceWorker, security.autoCsp, compiler and locales', () {
    final off = normalize({'serviceWorker': false, 'security': {'autoCsp': false}});
    expect(off.serviceWorker, isNull);
    expect(off.autoCsp, isFalse);
    expect(off.index!.preloadInitial, isTrue);
    final on = normalize({'serviceWorker': true, 'security': {'autoCsp': true}});
    expect(on.serviceWorker, p.join(root, 'ngsw-config.json'));
    expect(on.autoCsp, isTrue);
    expect(on.autoCspUnsafeEval, isFalse);
    // No preloads with a service worker, as in the CLI.
    expect(on.index!.preloadInitial, isFalse);
    expect(normalize({'serviceWorker': 'web/sw.json'}).serviceWorker, p.join(root, 'web', 'sw.json'));
    expect(normalize({'security': {'autoCsp': {'unsafeEval': true}}}).autoCspUnsafeEval, isTrue);
    final wasm = normalize({'compiler': 'dart2wasm', 'optimization': true});
    expect(wasm.compiler, ApplicationCompiler.dart2wasm);
    expect(wasm.effectiveOptimizationLevel, 2);
    expect(normalize({'compiler': 'dart2wasm'}).effectiveOptimizationLevel, 0);
    final localized = normalizeApplicationOptions(root, {'browser': 'web/main.dart'},
        locales: const [LocaleOutput('fr'), LocaleOutput('es', subPath: '')]);
    expect([for (final l in localized.locales) (l.locale, l.subPath)], [('fr', 'fr'), ('es', '')]);
  });

  test('server, prerender, appShell and outputMode, normalized as in the CLI', () {
    File(p.join(root, 'lib', 'main.server.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    final legacy = normalize({'server': 'lib/main.server.dart', 'prerender': true});
    expect(legacy.server, p.join(root, 'lib', 'main.server.dart'));
    expect(legacy.prerender!.discoverRoutes, isTrue);
    expect(legacy.prerender!.format, 'directory');
    expect(legacy.index!.output, indexHtmlCsr);
    expect(legacy.generateDedicatedSsrContent, isTrue);
    final object = normalize({
      'server': 'lib/main.server.dart',
      'prerender': {'routesFile': 'routes.txt', 'discoverRoutes': false},
    });
    expect(object.prerender!.routesFile, p.join(root, 'routes.txt'));
    expect(object.prerender!.discoverRoutes, isFalse);
    // outputMode: the prerendering of the routes of the server, "format" only.
    final static = normalize({'server': 'lib/main.server.dart', 'outputMode': 'static', 'prerender': {'format': 'file'}});
    expect(static.outputMode, 'static');
    expect(static.prerender!.format, 'file');
    expect(static.prerender!.discoverRoutes, isTrue);
    expect(static.warnings, isEmpty);
    final warned = normalize({'server': 'lib/main.server.dart', 'outputMode': 'static', 'prerender': true, 'appShell': true});
    expect(warned.warnings, [
      'The "prerender" option has no effect when "outputMode" is specified (only "format" is supported).',
      'The "appShell" option is not considered when "outputMode" is specified.',
    ]);
    expect(warned.appShell, isFalse);
    // Without "server", outputMode prerenders nothing.
    expect(normalize({'outputMode': 'static'}).prerender, isNull);
    // The app shell alone keeps index.html, as in the CLI.
    final shell = normalize({'server': 'lib/main.server.dart', 'appShell': true});
    expect(shell.appShell, isTrue);
    expect(shell.prerender, isNull);
    expect(shell.index!.output, 'index.html');
    // The command line.
    final cli = normalize({}, const ApplicationOverrides(server: 'lib/main.server.dart', prerender: true));
    expect(cli.prerender, isNotNull);
    expect(() => normalize({'prerender': true}), fails('The "server" option is required'));
    expect(() => normalize({'server': 'lib/main.server.dart', 'prerender': true, 'index': false}),
        fails('The "index" option cannot be set to false'));
    expect(() => normalize({'server': 'lib/main.server.dart', 'prerender': true, 'security': {'autoCsp': true}}),
        fails('Cannot set both SSR and auto-CSP at the same time.'));
    expect(() => normalize({'ssr': true}), fails('The "server" option is required'));
    expect(() => normalize({'server': ''}), fails('cannot be an empty string'));
    expect(() => normalize({'server': 'lib/missing.dart', 'prerender': true}), fails('does not exist'));
    expect(() => normalize({'server': 'lib/main.server.dart', 'prerender': {'format': 'x'}}),
        fails('"prerender.format" must be directory or file'));
  });

  test('ssr and outputMode server, normalized as in the CLI', () {
    File(p.join(root, 'lib', 'main.server.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    File(p.join(root, 'bin', 'server.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
    final server = normalize({
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
      'security': {'allowedHosts': ['example.com', '*.example.com']},
      'outputPath': {'base': 'dist/x', 'server': 'srv'},
    });
    expect(server.ssr, isTrue);
    expect(server.ssrEntry, p.join(root, 'bin', 'server.dart'));
    expect(server.writesServer, isTrue);
    expect(server.serverOutput, p.join(root, 'dist', 'x', 'srv'));
    expect(server.allowedHosts, ['example.com', '*.example.com']);
    // The routes of the server are prerendered; the client page is index.csr.html.
    expect(server.prerender, isNotNull);
    expect(server.index!.output, indexHtmlCsr);
    expect(server.generateDedicatedSsrContent, isTrue);
    // The legacy SSR: "ssr" without outputMode.
    final legacy = normalize({'server': 'lib/main.server.dart', 'ssr': {'entry': 'bin/server.dart'}});
    expect(legacy.writesServer, isTrue);
    expect(legacy.prerender, isNull);
    expect(legacy.index!.output, indexHtmlCsr);
    final noEntry = normalize({'server': 'lib/main.server.dart', 'ssr': true});
    expect(noEntry.writesServer, isFalse);
    expect(noEntry.warnings, contains(contains('"ssr" option without "entry" writes no server')));
    // The static output writes no server.
    final static = normalize({'server': 'lib/main.server.dart', 'outputMode': 'static', 'ssr': {'entry': 'bin/server.dart'}});
    expect(static.writesServer, isFalse);
    // Without "server", outputMode turns ssr off (as the CLI does).
    expect(normalize({'outputMode': 'static', 'ssr': true}).ssr, isFalse);
    // --ssr keeps the entry of ngx.json; --no-ssr turns it off.
    final cli = normalize({'server': 'lib/main.server.dart', 'ssr': {'entry': 'bin/server.dart'}},
        const ApplicationOverrides(ssr: true));
    expect(cli.ssrEntry, p.join(root, 'bin', 'server.dart'));
    expect(normalize({'server': 'lib/main.server.dart', 'ssr': {'entry': 'bin/server.dart'}}, const ApplicationOverrides(ssr: false)).ssr,
        isFalse);
    expect(() => normalize({'outputMode': 'server'}), fails('The "server" option is required when "outputMode" is set to "server".'));
    expect(() => normalize({'server': 'lib/main.server.dart', 'outputMode': 'server'}),
        fails('The "ssr.entry" option is required when "outputMode" is set to "server".'));
    expect(() => normalize({'server': 'lib/main.server.dart', 'outputMode': 'server', 'ssr': {'entry': 'bin/missing.dart'}}),
        fails('does not exist'));
    expect(() => normalize({'security': {'allowedHosts': [1]}}), fails('"security.allowedHosts" must be a list of hosts'));
    // The server output of a localized application: one server application
    // per locale.
    final localizedServer = normalizeApplicationOptions(
        root,
        {
          'browser': 'web/main.dart',
          'server': 'lib/main.server.dart',
          'outputMode': 'server',
          'ssr': {'entry': 'bin/server.dart'}
        },
        locales: const [LocaleOutput('fr'), LocaleOutput('de')]);
    expect(localizedServer.writesServer, isTrue);
    expect([for (final l in localizedServer.locales) l.locale], ['fr', 'de']);
  });

  test('isApplication and the built-in configurations', () {
    expect(isApplication({}, const ApplicationOverrides()), isFalse);
    expect(isApplication({'browser': 'web/main.dart'}, const ApplicationOverrides()), isTrue);
    expect(isApplication({}, const ApplicationOverrides(browser: 'web/main.dart')), isTrue);
    expect(loadProjectOptions(root, configurations: ['production'])['outputHashing'], 'all');
    expect(loadProjectOptions(root, configurations: ['development'])['extractLicenses'], false);
    File(p.join(root, 'ngx.json')).writeAsStringSync('{"browser": "web/main.dart", "configurations": {"production": {}}}');
    expect(loadProjectOptions(root, configurations: ['production'])['outputHashing'], isNull);
  });
}
