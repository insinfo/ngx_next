// The tests of browserslist 4.29.6 for what is ported.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/third_party/browserslist/browserslist.dart';
import 'package:test/test.dart';

BrowserVersions _browser(String name, List<String> released, [List<String>? versions, Map<String, int?>? dates]) =>
    BrowserVersions(name, released: released, versions: versions ?? released, releaseDates: dates ?? const {});

Matcher _throws(Pattern message) =>
    throwsA(isA<BrowserslistError>().having((e) => e.message, 'message', contains(message)));

final _noConfig = BrowserslistConfig(environment: const {});

List<String> _select(Object queries,
        {BrowserData? data, Map<String, Map<String, num?>>? usage, DateTime? now, bool ignoreUnknownVersions = false}) =>
    Browserslist(
            data: usage == null ? data : BrowserData(browsers: [...BrowserData.caniuse.browsers.values], usage: usage),
            now: now,
            config: _noConfig,
            ignoreUnknownVersions: ignoreUnknownVersions)
        .resolve(queries is String ? [queries] : queries as List<String>);

void main() {
  group('parser', () {
    test('parses queries', () {
      expect(parseBrowserQueries(['last 2 version and >1%, not ie 11']).map((q) => '${q.query}: $q'), [
        'last 2 version: lastVersions[2] or',
        '>1%: popularity[>, 1] and',
        'not ie 11: browserVersion[ie, 11] not or',
      ]);
      expect(parseBrowserQueries(['ie 6 or', 'ie 7 and', 'ie <= 6']).map((q) => '${q.query}: $q'), [
        'ie 6: browserVersion[ie, 6] or',
        'ie 7: browserVersion[ie, 7] or',
        'ie <= 6: browserRay[ie, <=, 6] and',
      ]);
    });

    test('negations', () {
      for (final operator in ['Not', 'nOt', 'NOT']) {
        final query = '$operator IE 11';
        expect(_select('ie >= 9, $query'), ['ie 10', 'ie 9']);
        expect(_select('ie >= 9 and $query'), ['ie 10', 'ie 9']);
        expect(_select(['ie >= 9', query]), ['ie 10', 'ie 9']);
        expect(() => _select(query), _throws('Write any browsers query (for instance, `defaults`) before `$query`'));
      }
      expect(_select('ie >= 9, not  ie 11'), ['ie 10', 'ie 9']);
      expect(_select(['ie >= 9', 'not\tie 11']), ['ie 10', 'ie 9']);
      expect(_select(['ie >= 9', 'not ie 11', 'not ie 10', 'ie 10']), ['ie 10', 'ie 9']);
    });

    test('and', () {
      expect(_select('ie >= 6, ie <= 7'), ['ie 11', 'ie 10', 'ie 9', 'ie 8', 'ie 7', 'ie 6', 'ie 5.5']);
      expect(_select('ie >= 6 and ie <= 7'), ['ie 7', 'ie 6']);
      expect(_select('ie < 11 and not ie 7'), ['ie 10', 'ie 9', 'ie 8', 'ie 6', 'ie 5.5']);
    });

    test('continues in the next query', () {
      expect(_select(['ie >= 6 and', 'ie <= 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie >= 6 AND\t', '\tie <= 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6 or', 'ie 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6 OR\t', 'ie 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6,', 'ie 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6 or', 'ie 7 and', 'ie <= 6']), ['ie 6']);
      expect(_select(['ie 6 and', 'ie 7', 'ie 8']), ['ie 8']);
      expect(_select(['ie >= 6 and', 'not ie > 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6', 'ie 7']), ['ie 7', 'ie 6']);
      expect(_select(['ie 6', 'ie 7 and ie <= 6']), ['ie 6']);
      expect(_select(['', 'ie 6', '']), ['ie 6']);
      for (final queries in [
        ['ie 6 and'],
        ['ie 6 or'],
        ['ie 6 and', ''],
        ['ie 6 and', 'or ie 7'],
        ['ie 6 and or', 'ie 7'],
        ['ie 6,'],
        [',', 'ie 7'],
        [' and ', 'ie 7'],
      ]) {
        expect(() => _select(queries), _throws('Unknown browser query'), reason: '$queries');
      }
    });

    test('trims, removes duplicates and sorts', () {
      expect(_select(['ie 11 ', ' ie 10']), ['ie 11', 'ie 10']);
      expect(_select('ie 11 , ie 10'), ['ie 11', 'ie 10']);
      expect(_select('ie 10, ie 10'), ['ie 10']);
      expect(_select(<String>[]), isEmpty);
      expect(_select(''), isEmpty);
      expect(_select(['ff 10', 'ie 11', 'ie 6', 'ie 10', 'ff 9']),
          ['firefox 10', 'firefox 9', 'ie 11', 'ie 10', 'ie 6']);
      expect(_select(['ios_saf 7', 'ie 11', 'ie 6', 'ios_saf 10']),
          ['ie 11', 'ie 6', 'ios_saf 10.0-10.2', 'ios_saf 7.0-7.1']);
    });

    test('unknown queries', () {
      expect(() => _select('good'), _throws('Unknown browser query `good`'));
      expect(() => _select('IE === 9'), _throws('Unknown browser query `IE === 9`'));
      expect(() => _select('IE'), _throws('Specify versions in Browserslist query for browser IE'));
    });
  });

  group('versions', () {
    test('of a browser', () {
      expect(_select('ie 10'), ['ie 10']);
      expect(_select('Explorer 10'), ['ie 10']);
      expect(_select('IE 10'), ['ie 10']);
      expect(() => _select('unknow 10'), _throws('Unknown browser unknow'));
      expect(() => _select('IE 1'), _throws('Unknown version 1 of IE'));
      expect(() => _select('chrome 70, ie 11, safari 12.2, safari 12'), _throws('Unknown version 12.2 of safari'));
      expect(() => _select('ie_mob 9'), _throws('Unknown version 9 of ie_mob'));
      expect(() => _select('op_mob 30'), _throws('Unknown version 30 of op_mob'));
      expect(_select('IE 1, IE 9', ignoreUnknownVersions: true), ['ie 9']);
      expect(_select('and_uc 10'), hasLength(1));
    });

    test('joined by Can I Use', () {
      for (final query in ['ios 7.0', 'ios 7.1', 'ios 7']) {
        expect(_select(query), ['ios_saf 7.0-7.1']);
      }
      expect(_select('ios 8.0'), ['ios_saf 8']);
    });

    test('with a name', () {
      expect(_select('safari tp'), ['safari TP']);
      expect(_select('Safari TP'), ['safari TP']);
      expect(_select('op_mini all'), ['op_mini all']);
      expect(_select('OperaMini All'), ['op_mini all']);
      expect(_select('PhantomJS 2.1'), ['safari 6']);
      expect(_select('phantomjs 1.9'), ['safari 5']);
    });

    test('of all the browsers', () {
      expect(_select(_select(['> 0%', 'dead'])), isNotEmpty);
    });

    test('Firefox ESR', () {
      final result = _select('Firefox ESR');
      expect(result, [matches(r'^firefox \d+$')]);
      expect(_select('ff esr'), result);
      expect(_select('fx esr'), result);
      expect(_select('ff >= esr and fx <= esr'), result);
      expect(_select('Firefox >= ESR'), everyElement(matches(r'^firefox \d+$')));
      expect(() => _select('Chrome >= ESR'), _throws('Unknown version ESR of Chrome'));
    });

    test('compared', () {
      final data = BrowserData(browsers: [
        _browser('ie', ['8', '9', '10', '11']),
        _browser('android', ['4.2-4.3']),
        _browser('and_qq', ['1.2']),
        _browser('ios_saf', ['15.0', '15.6-15.8', '16.0']),
      ]);
      const ios = ['ios_saf 16.0', 'ios_saf 15.6-15.8', 'ios_saf 15.0'];
      for (final MapEntry(key: query, value: expected) in {
        'ie > 9': ['ie 11', 'ie 10'],
        'ie >= 10': ['ie 11', 'ie 10'],
        'ie < 10': ['ie 9', 'ie 8'],
        'ie <= 9': ['ie 9', 'ie 8'],
        'Explorer > 10': ['ie 11'],
        'ie<=9': ['ie 9', 'ie 8'],
        'android >= 4.2': ['android 4.2-4.3'],
        'android >= 4.3': ['android 4.2-4.3'],
        'and_qq > 0': ['and_qq 1.2'],
        'ios >= 15.7.2': ios.sublist(0, 2),
        'ios > 15.7.2': ios.sublist(0, 2),
        'ios <= 15.7.2': ios.sublist(1),
        'ios < 15.7.2': ios.sublist(1),
        'ios > 15.8': ios.sublist(0, 1),
        'ios >= 15.8': ios.sublist(0, 2),
        'ios > 15.6': ios.sublist(0, 2),
        'ios >= 15.6': ios.sublist(0, 2),
        'ios < 15.8': ios.sublist(1),
        'ios <= 15.8': ios.sublist(1),
        'ios < 15.6': ios.sublist(2),
        'ios <= 15.6': ios.sublist(1),
      }.entries) {
        expect(_select(query, data: data), expected, reason: query);
      }
      expect(() => _select('unknown > 10', data: data), _throws('Unknown browser unknown'));
    });

    test('in a range', () {
      final data = BrowserData(browsers: [
        _browser('ie', ['8', '9', '10', '11']),
        _browser('android', ['4.2-4.3', '4.4', '4.4.3-4.4.4', '37']),
        _browser('ios_saf', ['15.0', '15.6-15.8', '16.0']),
      ]);
      expect(_select('ie 8-10', data: data), ['ie 10', 'ie 9', 'ie 8']);
      expect(_select('ie 1-12', data: data), ['ie 11', 'ie 10', 'ie 9', 'ie 8']);
      expect(_select('android 4.3-37', data: data),
          ['android 37', 'android 4.4.3-4.4.4', 'android 4.4', 'android 4.2-4.3']);
      expect(_select('ios 15.7-16', data: data), ['ios_saf 16.0', 'ios_saf 15.6-15.8']);
      expect(_select('ios 15.8-16', data: data), ['ios_saf 16.0', 'ios_saf 15.6-15.8']);
      expect(_select('ios 15-15.7', data: data), ['ios_saf 15.6-15.8', 'ios_saf 15.0']);
      expect(() => _select('unknown 4-7', data: data), _throws('Unknown browser unknown'));
    });

    test('dead', () {
      expect(_select('dead'), contains('ie 10'));
      expect(_select('Dead'), _select('dead'));
    });

    test('defaults', () {
      final defaults = Browserslist(config: _noConfig).defaults;
      expect(_select('defaults, ie 6'), _select([...defaults, 'ie 6']));
      expect(_select('Defaults'), _select(defaults));
    });

    test('the names in the documentation', () {
      expect(_select('last 1 version').map((browser) => browser.split(' ').first), [
        'and_chr', 'and_ff', 'and_qq', 'and_uc', 'android', 'baidu', 'bb', 'chrome', 'edge', 'firefox', 'ie', //
        'ie_mob', 'ios_saf', 'kaios', 'op_mini', 'op_mob', 'opera', 'safari', 'samsung',
      ]);
    });
  });

  test('last versions', () {
    final data = BrowserData(browsers: [
      _browser('ie', ['9', '10', '11']),
      _browser('edge', ['12'], ['12', '13']),
      _browser('chrome', ['36', '37', '38', '39'], ['36', '37', '38', '39', '40']),
      _browser('bb', ['8']),
      _browser('firefox', []),
      _browser('android', ['4.4', '4.4.3-4.4.4', '39']),
      _browser('opera', ['85', '86'], ['85', '86', '87']),
      _browser('op_mob', ['12', '12.1', '17']),
    ]);
    expect(_select('last 2 versions', data: data), [
      'android 39', 'bb 8', 'chrome 39', 'chrome 38', 'edge 12', 'ie 11', 'ie 10', 'op_mob 17', 'opera 86', //
      'opera 85',
    ]);
    const last = ['android 39', 'bb 8', 'chrome 39', 'edge 12', 'ie 11', 'op_mob 17', 'opera 86'];
    expect(_select('last 1 version', data: data), last);
    expect(_select('Last 01 Version', data: data), last);
    expect(_select('last 3 android versions', data: data), ['android 39']);
    expect(_select('last 4 android versions', data: data), ['android 39', 'android 4.4.3-4.4.4']);
    expect(_select('last 4 op_mob versions', data: data), ['op_mob 17']);
    expect(_select('last 5 op_mob versions', data: data), ['op_mob 17', 'op_mob 12.1']);
  });

  test('last major versions', () {
    final data = BrowserData(browsers: [
      _browser('ie', ['9', '10', '11']),
      _browser('edge', ['8', '9', '10', '11.0.1', '11.1', '12'], ['8', '9', '10', '11.0.1', '11.1', '12', '13']),
      _browser('chrome', ['37', '38', '39'], ['37', '38', '39', '40']),
      _browser('bb', ['8', '10'], ['8']),
      _browser('firefox', []),
      _browser('android', ['4.4', '4.4.3-4.4.4', '39']),
    ]);
    expect(_select('last 2 major versions', data: data), [
      'android 39', 'bb 10', 'bb 8', 'chrome 39', 'chrome 38', 'edge 12', 'edge 11.1', 'edge 11.0.1', 'ie 11', //
      'ie 10',
    ]);
    const last = ['android 39', 'bb 10', 'chrome 39', 'edge 12', 'ie 11'];
    expect(_select('last 1 major version', data: data), last);
    expect(_select('Last 01 MaJoR Version', data: data), last);
    expect(_select('last 2 edge major versions', data: data), ['edge 12', 'edge 11.1', 'edge 11.0.1']);
    expect(_select('last 1 bb major version', data: data), ['bb 10']);
    expect(_select('last 3 Chrome major versions', data: data), ['chrome 39', 'chrome 38', 'chrome 37']);
    expect(_select('last 2 android major versions', data: data), ['android 39']);
    expect(_select('last 2 bb major versions', data: data), ['bb 10', 'bb 8']);
    expect(_select('last 3 bb major versions', data: data), ['bb 10', 'bb 8']);
  });

  test('unreleased versions', () {
    final data = BrowserData(browsers: [
      _browser('ie', ['9', '10', '11']),
      _browser('edge', ['12'], ['12', '13']),
      _browser('chrome', ['37', '38', '39'], ['37', '38', '39', '40']),
    ]);
    expect(_select('unreleased versions', data: data), ['chrome 40', 'edge 13']);
    expect(_select('Unreleased Versions', data: data), ['chrome 40', 'edge 13']);
    expect(_select('unreleased Edge versions', data: data), ['edge 13']);
    expect(_select('Unreleased Chrome versions', data: data), ['chrome 40']);
  });

  test('last years', () {
    int at(int year, int month, int day) => DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ 1000;
    final data = BrowserData(browsers: [
      _browser('ie', ['9', '10', '11'], null, {'9': at(2011, 3, 14), '10': at(2012, 9, 4), '11': at(2013, 10, 17)}),
      _browser('edge', ['12', '13', '14', '15', '16'], null, {
        '12': at(2015, 7, 29), '13': at(2015, 11, 12), '14': at(2016, 8, 2), '15': at(2017, 4, 11), //
        '16': at(2017, 10, 17),
      }),
    ]);
    List<String> select(String query) => _select(query, data: data, now: DateTime.utc(2018));
    expect(select('last 2 years'), ['edge 16', 'edge 15', 'edge 14']);
    expect(select('last 1 year'), ['edge 16', 'edge 15']);
    expect(select('last 1.4 years'), ['edge 16', 'edge 15']);
    expect(select('Last 5 years'), ['edge 16', 'edge 15', 'edge 14', 'edge 13', 'edge 12', 'ie 11']);
  });

  test('since', () {
    final data = BrowserData(browsers: [
      _browser('ie', [], ['1', '2', '3'], {'1': 0, '2': 1485907200, '3': 1487116800}),
      _browser('safari', [], ['TP'], {'1': 1451606400, 'TP': null}),
    ]);
    for (final MapEntry(key: query, value: expected) in {
      'since 1970': ['ie 3', 'ie 2', 'ie 1', 'safari 1'],
      'Since 1970': ['ie 3', 'ie 2', 'ie 1', 'safari 1'],
      'since 2017-02': ['ie 3', 'ie 2'],
      'since\t2017-02': ['ie 3', 'ie 2'],
      'since 2017-02-10': ['ie 3'],
      'since   2017-02-10': ['ie 3'],
    }.entries) {
      expect(_select(query, data: data), expected, reason: query);
    }
  });

  group('usage', () {
    const usage = {
      'global': {'ie 8': 1, 'ie 9': 5, 'ie 10': 10.1, 'ie 11': 75},
      'US': {'ie 8': 2, 'ie 9': 4.4},
      'alt-us': {'ie 8': 25, 'ie 9': 10},
    };

    test('popularity', () {
      for (final MapEntry(key: query, value: expected) in {
        '> 10%': ['ie 11', 'ie 10'],
        '>10%': ['ie 11', 'ie 10'],
        '>= 5%': ['ie 11', 'ie 10', 'ie 9'],
        '< 5%': ['ie 8'],
        '<= 5%': ['ie 9', 'ie 8'],
        '> 10.2%': ['ie 11'],
        '> .2%': ['ie 11', 'ie 10', 'ie 9', 'ie 8'],
        '> 3% in us': ['ie 9'],
        '> 10% in Alt-US': ['ie 8'],
      }.entries) {
        expect(_select(query, usage: usage), expected, reason: query);
      }
      expect(() => _select('> 1% in BR'), _throws('ngx only has the global one'));
    });

    test('cover', () {
      const usage = {
        'global': {'ie 5': 50, 'ie 11': 10},
        'US': {'ie 8': 2, 'ie 9': 4.4, 'ie 10': null, 'ie 11': 0},
        'alt-us': {'ie 8': 25, 'ie 9': 10},
      };
      for (final MapEntry(key: query, value: expected) in {
        'Cover 0.1%': ['ie 5'],
        'cover 0.1% in us': ['ie 9'],
        'Cover 0.1% in Alt-US': ['ie 8'],
        'cover 10% in US': ['ie 9', 'ie 8'],
      }.entries) {
        expect(_select(query, usage: usage), expected, reason: query);
      }
    });

    test('replaces the version 0', () {
      expect(_select('> 1%', usage: {'global': {'and_chr 0': 40}}), [matches(r'^and_chr [1-9]')]);
    });
  });

  group('baseline', () {
    final now = DateTime.utc(2026, 12, 1);
    List<String> select(String query) => _select(query, now: now);

    test('of a year', () {
      const core = ['chrome 87', 'edge 87', 'firefox 83', 'safari 14', 'ios_saf 14.0-14.4'];
      expect(select('baseline 2020'), containsAll(core));
      expect(select('baseline 2020'), isNot(contains('chrome 86')));
      expect(select('baseline 2020 with downstream including kaios'),
          containsAll([...core, 'samsung 14.0', 'opera 73', 'kaios 3.0-3.1']));
      expect(() => select('baseline 2001'), _throws('before 2002'));
      expect(() => select('baseline 2027'), _throws('in the future'));
      expect(select('baseline 2010'), containsAll(['chrome 4', 'safari 3.1']));
    });

    test('widely and newly available', () {
      expect(select('BASELINE NEWLY AVAILABLE'), select('baseline widely available on 2029-06-01'));
      expect(select('baseline widely available'), select('baseline widely available on 2026-12-01'));
      expect(() => select('baseline newly available on 2022-07-01'),
          _throws('Using newly available with a date is not supported'));
    });

    test('with KaiOS alone', () {
      for (final query in [
        'baseline widely available',
        'baseline newly available',
        'baseline 2020',
        'baseline widely available on 2022-07-01',
      ]) {
        final core = select(query);
        final extra = select('$query including kaios').where((browser) => !core.contains(browser));
        expect(extra, everyElement(startsWith('kaios ')), reason: query);
      }
      expect(select('baseline 2020 including kaios').toSet().difference(select('baseline 2020').toSet()),
          {'kaios 3.0-3.1'});
    });

    test('the browsers of Angular 22', () {
      final browsers = select('baseline widely available on 2026-05-07');
      expect({
        for (final name in ['chrome', 'edge', 'firefox', 'ios_saf', 'safari'])
          browsers.lastWhere((browser) => browser.startsWith('$name ')),
      }, {
        'chrome 119', 'edge 119', 'firefox 119', 'ios_saf 17.0', 'safari 17.0', //
      });
    });
  });

  test('supports', () {
    final data = BrowserData(browsers: [
      _browser('and_chr', ['81']),
      _browser('chrome', ['79', '80', '81'], ['79', '80', '81', '82']),
      _browser('ie', ['10', '11']),
    ], features: {
      'rtcpeerconnection': {
        'and_chr': {'81'},
        'chrome': {'~81', '82'},
        'ie': {},
      },
    });
    const all = ['and_chr 81', 'chrome 82', 'chrome 81'];
    expect(_select('supports rtcpeerconnection', data: data), all);
    expect(_select('Supports rtcpeerconnection', data: data), all);
    expect(_select('partially     supports rtcpeerconnection', data: data), all);
    expect(_select('FULLY SUPPORTS rtcpeerconnection', data: data), all.sublist(0, 2));
    expect(() => _select('supports wrong-feature-name'), _throws('ngx only has the data of `es6-module`'));
    final modules = _select('supports es6-module');
    expect(modules, containsAll(['chrome 61', 'safari 10.1', 'safari TP', 'edge 16', 'and_chr 159']));
    expect(modules, isNot(anyElement(anyOf('chrome 60', 'safari 10', startsWith('ie ')))));
    expect(_select('fully supports es6-module'), isNot(contains('safari 10.1')));
  });

  test('queries that ngx does not support', () {
    for (final query in [
      'node 18', 'current node', 'maintained node versions', 'last 2 electron versions', 'electron >= 10', //
      'last 1 node major version', 'node 10 - 12', 'unreleased electron versions',
      'extends browserslist-config-x', '> 1% in browserslist-config-x stats', 'cover 1% in browserslist-config-x stats',
    ]) {
      expect(() => _select(query), _throws('is not supported'), reason: query);
    }
  });

  group('configuration', () {
    late Directory root;
    setUp(() => root = Directory(Directory.systemTemp.createTempSync('browserslist').resolveSymbolicLinksSync()));
    tearDown(() => root.deleteSync(recursive: true));

    String path(String name) => [root.path, ...name.split('/')].join(Platform.pathSeparator);

    void write(String name, Object content) => File(path(name))
      ..createSync(recursive: true)
      ..writeAsStringSync(content is String ? content : jsonEncode(content));

    List<String>? load(String from, [Map<String, String> environment = const {}]) =>
        BrowserslistConfig(environment: {'BROWSERSLIST_ROOT_PATH': root.path, ...environment}).load(path(from));

    test('syntax', () {
      const parse = BrowserslistConfig.parse;
      expect(parse('ie 10\n> 1%'), {
        'defaults': ['ie 10', '> 1%'],
      });
      expect(parse('ie 10, > 1%'), {
        'defaults': ['ie 10', '> 1%'],
      });
      expect(parse('# support list\r\nie 10#bad\r\n> 1%'), {
        'defaults': ['ie 10', '> 1%'],
      });
      expect(parse('ie 9\n\n [ test] \n \n  > 1%\n'), {
        'defaults': ['ie 9'],
        'test': ['> 1%'],
      });
      expect(() => parse('[test]\nie 10\n[production test]\nie 11'),
          _throws('Duplicate section test in Browserslist config'));
    });

    test('is found in the project or above it', () {
      write('a/b/c.css', '');
      expect(load('a/b'), isNull);
      write('browserslist', '# File for test\nie 11\nie 10');
      expect(load('a/b'), ['ie 11', 'ie 10']);
      expect(load('a/b/c.css'), ['ie 11', 'ie 10']);
      expect(load('a/b', {'BROWSERSLIST_ROOT_PATH': path('a')}), isNull);
      write('a/package.json', {
        'browserslist': ['ie 9', 'ie 10'],
      });
      expect(load('a/b'), ['ie 9', 'ie 10']);
      write('a/b/.browserslistrc', 'ie 8');
      expect(load('a/b'), ['ie 8']);
      expect(load('a/b', {'BROWSERSLIST': 'ie 7'}), ['ie 7']);
      expect(load('a/b', {'BROWSERSLIST_CONFIG': path('browserslist')}), ['ie 11', 'ie 10']);
      expect(() => load('a/b', {'BROWSERSLIST_CONFIG': path('none')}), _throws("Can't read"));
    });

    test('environments', () {
      write('file/browserslist',
          'ie 11\nie 10\n\n[development]\nff 50\nchrome 55\n\n[production staging]\nie 9\nopera 41\n');
      expect(load('file'), ['ie 9', 'opera 41']);
      expect(load('file', {'NODE_ENV': 'staging'}), ['ie 9', 'opera 41']);
      expect(load('file', {'NODE_ENV': 'test'}), ['ie 11', 'ie 10']);
      expect(load('file', {'NODE_ENV': 'test', 'BROWSERSLIST_ENV': 'development'}), ['ff 50', 'chrome 55']);
      write('package/package.json', {
        'browserslist': {
          'development': ['chrome 55', 'firefox 50'],
          'production': 'ie 9, opera 41',
        },
      });
      expect(load('package'), ['ie 9, opera 41']);
      expect(load('package', {'NODE_ENV': 'development'}), ['chrome 55', 'firefox 50']);
      expect(load('package', {'NODE_ENV': 'test'}), isNull);
    });

    test('package.json', () {
      write('string/package.json', {'browserslist': 'ie 9, ie 8'});
      expect(load('string'), ['ie 9, ie 8']);
      write('empty/package.json', {'browserslist': '', 'browserlist': 'ie 9'});
      expect(load('empty'), isNull);
      write('none/package.json', {'browserslist': <String>[]});
      expect(load('none'), isEmpty);
      write('dependency/package.json', {
        'devDependencies': {'browserslist': '*'},
      });
      expect(load('dependency'), isNull);
      for (final (i, wrong) in [
        {'ie': 10},
        [1],
        5,
      ].indexed) {
        write('wrong$i/package.json', {'browserslist': wrong});
        expect(() => load('wrong$i'), _throws('Browserslist config should'));
      }
      write('browserslist', 'ie 11');
      write('broken/package.json', '{\n  "browserslist": [\n');
      final warnings = <String>[];
      expect(
          BrowserslistConfig(environment: const {}, onWarning: warnings.add).load(path('broken')), ['ie 11']);
      expect(warnings, [contains('Could not parse ')]);
    });

    test('names with a typo', () {
      for (final (typo, name) in const [('.browserlistrc', '.browserslistrc'), ('browserlist', 'browserslist')]) {
        write('$name.d/$typo', 'ie 9');
        expect(() => load('$name.d'), _throws('`$typo` instead of `$name` in ${path('$name.d')}'));
        write('$name.d/$name', 'ie 11');
        expect(load('$name.d'), ['ie 11']);
      }
      write('package.json', {
        'browserlist': ['ie 9'],
        'devDependencies': {'browserslist': '*'},
      });
      expect(() => load('.'), _throws('`browserlist` key instead of `browserslist`'));
    });

    test('in two files', () {
      const package = {'browserslist': 'ie 9'};
      write('1/browserslist', 'ie 9');
      write('1/package.json', package);
      expect(() => load('1'), _throws('contains both browserslist and package.json'));
      write('2/.browserslistrc', 'ie 9');
      write('2/package.json', package);
      expect(() => load('2'), _throws('contains both .browserslistrc and package.json'));
      write('3/browserslist', 'ie 9');
      write('3/.browserslistrc', 'ie 9');
      expect(() => load('3'), _throws('contains both .browserslistrc and browserslist'));
    });

    test('in a query', () {
      write('browserslist', 'ie 11\n[development]\nff 50\nchrome 55');
      List<String> select(String query, [String environment = 'development']) => Browserslist(
              path: root.path, config: BrowserslistConfig(environment: {'BROWSERSLIST_ENV': environment}))
          .resolve([query]);
      expect(select('browserslist config, not chrome >0'), ['firefox 50']);
      expect(select('browserslist  config, not chrome >0'), ['firefox 50']);
      write('browserslist', 'browserslist config');
      expect(() => select('browserslist config'), _throws('is in the configuration itself'));
    });

    test('usage statistics', () {
      List<String> select(String query, [Map<String, String> environment = const {}]) => Browserslist(
              path: path('a'),
              config: BrowserslistConfig(environment: {'BROWSERSLIST_ROOT_PATH': root.path, ...environment}))
          .resolve([query]);
      Directory(path('a')).createSync();
      expect(() => select('cover 70% in my stats'), _throws('statistics was not provided'));
      const stats = {
        'ie': {'8': 0.1, '9': 0.7, '10': 5.3, '11': 10.4},
        'chrome': {'34': 0.2, '35': 0.7, '36': 2.3, '37': 3.5, '999': null},
      };
      write('browserslist-stats.json', {'dataByBrowser': stats});
      write('other.json', {
        'ie': {'11': 10, '10': 0},
        'and_chr': {'53': 30},
      });
      for (final MapEntry(key: query, value: expected) in {
        '> 10% in my stats': ['ie 11'],
        '>10% In My Stats': ['ie 11'],
        '>= 5.3% in my stats': ['ie 11', 'ie 10'],
        '< 0.5% in my stats': ['chrome 34', 'ie 8'],
        '<= 2.3% in my stats': ['chrome 36', 'chrome 35', 'chrome 34', 'ie 9', 'ie 8'],
        'Cover 1% In My Stats': ['ie 11'],
        'cover 20% in my stats': ['chrome 37', 'chrome 36', 'ie 11', 'ie 10'],
        'cover 30% in my stats': [
          'chrome 37', 'chrome 36', 'chrome 35', 'chrome 34', 'ie 11', 'ie 10', 'ie 9', 'ie 8', //
        ],
      }.entries) {
        expect(select(query), expected, reason: query);
      }
      expect(select('cover 90% in my stats', {'BROWSERSLIST_STATS': path('other.json')}),
          [matches(r'^and_chr 1\d\d$'), 'ie 11']);
      expect(() => select('> 1% in my stats', {'BROWSERSLIST_STATS': path('no.json')}), _throws("Can't read"));
    });
  });
}
