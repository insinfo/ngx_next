@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/application/assets.dart';
import 'package:ngx_next/src/cli/application/licenses.dart';
import 'package:ngx_next/src/cli/application/options.dart';
import 'package:ngx_next/src/cli/application/stats_table.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart' show PackageConfig;
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('ngx_application'));
  tearDown(() => temp.deleteSync(recursive: true));

  /// [rel] (with `/` separators) in [temp], on this platform.
  String path(String rel) => p.joinAll([temp.path, ...rel.split('/')]);

  void write(String rel, [String text = '']) => File(path(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('Glob (picomatch, dot: true)', () {
    test('matches', () {
      bool m(String glob, String path) => Glob(glob).matches(path);
      expect(m('**/*', 'a'), isTrue);
      expect(m('**/*', 'a/b/.c'), isTrue);
      expect(m('*.png', 'a.png'), isTrue);
      expect(m('*.png', 'x/a.png'), isFalse);
      expect(m('**/*.png', 'x/y/a.png'), isTrue);
      expect(m('**/*.png', 'a.png'), isTrue);
      expect(m('img/**', 'img'), isTrue);
      expect(m('img/**', 'img/a/b'), isTrue);
      expect(m('img/**', 'imgs/a'), isFalse);
      expect(m('a?.txt', 'ab.txt'), isTrue);
      expect(m('a?.txt', 'a/.txt'), isFalse);
      expect(m('[a-c].txt', 'b.txt'), isTrue);
      expect(m('[!a-c].txt', 'b.txt'), isFalse);
      expect(m('*.{png,jpg}', 'a.jpg'), isTrue);
      expect(m('{a,b/c}/*.js', 'b/c/x.js'), isTrue);
      expect(m('file{1..3}.txt', 'file2.txt'), isTrue);
      expect(m('file{1..3}.txt', 'file4.txt'), isFalse);
      expect(m(r'\*.txt', '*.txt'), isTrue);
      expect(m(r'\*.txt', 'a.txt'), isFalse);
      expect(isDynamicPattern('a/b.txt'), isFalse);
      expect(isDynamicPattern('*.txt'), isTrue);
    });
  });

  group('resolveAssets', () {
    test('globs with ignore patterns, default ignored files, output directories', () {
      write('public/favicon.ico');
      write('public/.gitkeep');
      write('public/img/a.png');
      write('public/img/.DS_Store');
      write('public/drafts/b.png');
      write('public/robots.txt');
      final files = resolveAssets(const [
        AssetPattern(glob: '**/*', input: 'public', output: '', ignore: ['drafts']),
        AssetPattern(glob: 'robots.txt', input: 'public', output: 'seo'),
        AssetPattern(glob: 'missing.txt', input: 'public', output: ''),
      ], temp.path);
      expect([for (final f in files) f.destination], ['favicon.ico', 'img/a.png', 'robots.txt', 'seo/robots.txt']);
      expect([for (final f in files) f.source],
          [path('public/favicon.ico'), path('public/img/a.png'), path('public/robots.txt'), path('public/robots.txt')]);
      expect(() => resolveAssets(const [AssetPattern(glob: '*', input: '../out', output: '')], path('public')),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('The ../out asset path'))));
    });

    test('normalizeAssetIgnorePatterns', () {
      expect(normalizeAssetIgnorePatterns(const ['a', 'b/', 'c*', 'd/**', '**']),
          ['**/.gitkeep', '**/.DS_Store', '**/Thumbs.db', 'a/**', 'b/**', 'c*', 'c*/**', 'd/**', '**']);
    });

    test('the default assets of web/: not sources, nor what the output writes', () {
      write('web/main.dart');
      write('web/styles.scss');
      write('web/_partial.sass');
      write('web/theme.less');
      write('web/index.html');
      write('web/styles.css');
      write('web/favicon.ico');
      write('web/img/logo.svg');
      write('web/media/logo-ABCDEFGH.svg');
      final web = path('web');
      final files = resolveDefaultAssets(web, {path('web/index.html'), path('web/styles.css'), path('web/media/logo-ABCDEFGH.svg')});
      expect([for (final f in files) f.destination], ['favicon.ico', 'img/logo.svg']);
      expect([for (final f in files) f.source], [path('web/favicon.ico'), path('web/img/logo.svg')]);
    });
  });

  group('extractLicenses', () {
    test('the packages dart2js read, with their license, and the SDK', () {
      write('app/pubspec.yaml', 'name: app\n');
      write('app/lib/app.dart');
      write('cache/b_pkg/lib/b.dart');
      write('cache/b_pkg/LICENSE',
          'Permission is hereby granted, free of charge, to any person obtaining a copy of this software');
      write('cache/a_pkg/lib/a.dart');
      write('cache/a_pkg/LICENSE.md', 'Some license of its own.');
      write('cache/c_pkg/lib/c.dart');
      write('sdk/lib/core/core.dart');
      write('sdk/LICENSE', 'Copyright 2012, the Dart project authors.\n\nRedistribution and use in source and binary '
          'forms, with or without modification, are permitted ... Neither the name of Google LLC nor ...');
      String uri(String rel) => Directory(path(rel)).uri.toString();
      write('app/.dart_tool/package_config.json', jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/'},
          {'name': 'b_pkg', 'rootUri': uri('cache/b_pkg'), 'packageUri': 'lib/'},
          {'name': 'a_pkg', 'rootUri': uri('cache/a_pkg'), 'packageUri': 'lib/'},
          {'name': 'c_pkg', 'rootUri': uri('cache/c_pkg'), 'packageUri': 'lib/'},
          {'name': 'unused', 'rootUri': uri('cache/unused'), 'packageUri': 'lib/'},
        ],
      }));
      final packages = PackageConfig.load(File(path('app/.dart_tool/package_config.json')));
      final text = extractLicenses([
        path('sdk/lib/core/core.dart'),
        path('app/lib/app.dart'),
        path('cache/b_pkg/lib/b.dart'),
        path('cache/a_pkg/lib/a.dart'),
        path('cache/c_pkg/lib/c.dart'),
      ], root: path('app'), sdkRoot: path('sdk'), packages: packages);
      final separator = '${'-' * 80}\n';
      expect(
          text,
          '\n$separator'
          'Package: a_pkg\nLicense: "SEE LICENSE IN LICENSE.md"\n\nSome license of its own.\n$separator'
          'Package: b_pkg\nLicense: "MIT"\n\nPermission is hereby granted, free of charge, to any person obtaining a copy '
          'of this software\n$separator'
          'Package: c_pkg\nLicense: undefined\n\n\n$separator'
          'Package: Dart SDK\nLicense: "BSD-3-Clause"\n\n${File(path('sdk/LICENSE')).readAsStringSync()}\n'
          '$separator');
    });

    test('detectLicense', () {
      expect(detectLicense('Apache License\n Version 2.0, January 2004'), 'Apache-2.0');
      expect(detectLicense('Redistribution and use in source and binary forms, with or without modification'), 'BSD-2-Clause');
      expect(
          detectLicense('Permission to use, copy, modify, and/or distribute this software for any purpose with or '
              'without fee is hereby granted'),
          'ISC');
      expect(detectLicense('Mozilla Public License Version 2.0'), 'MPL-2.0');
      expect(detectLicense('This is free and unencumbered software released into the public domain.'), 'Unlicense');
      // The license that starts first.
      expect(
          detectLicense('Permission is hereby granted, free of charge, to any person obtaining a copy\n...\n'
              'Apache License Version 2.0'),
          'MIT');
      expect(detectLicense('All rights reserved.'), isNull);
    });
  });

  group('stats table', () {
    test('formatSize', () {
      expect(formatSize(0), '0 bytes');
      expect(formatSize(999), '999 bytes');
      expect(formatSize(1000), '1.00 kB');
      expect(formatSize(331130), '331.13 kB');
      expect(formatSize(2500000), '2.50 MB');
    });

    test('the table of the CLI', () {
      final table = generateBuildStatsTable(const [
        BundleStats(initial: false, file: 'chunk-QPVEL42P.js', name: '-', rawSize: 2560, transferSize: 1400),
        BundleStats(initial: true, file: 'styles-FKMPCWJD.css', name: 'styles', rawSize: 642, transferSize: 642),
        BundleStats(initial: true, file: 'main-2HY3NUGA.js', name: 'main', rawSize: 331130, transferSize: 108320),
      ], colors: false, showTotalSize: true, showEstimatedTransferSize: true);
      expect(
          table,
          [
            'Initial chunk files | Names         |  Raw size | Estimated transfer size',
            'main-2HY3NUGA.js    | main          | 331.13 kB |               108.32 kB',
            'styles-FKMPCWJD.css | styles        | 642 bytes |               642 bytes',
            '',
            '                    | Initial total | 331.77 kB |               108.96 kB',
            '',
            'Lazy chunk files    | Names         |  Raw size | Estimated transfer size',
            'chunk-QPVEL42P.js   | -             |   2.56 kB |                 1.40 kB',
          ].join('\n'));
    });

    test('estimatedTransferSize: files under 1 kB as they are', () {
      expect(estimatedTransferSize(List.filled(1000, 65)), 1000);
      expect(estimatedTransferSize(List.filled(5000, 65)), lessThan(100));
    });
  });
}
