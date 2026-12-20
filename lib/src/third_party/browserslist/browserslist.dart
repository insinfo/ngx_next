// Port of browserslist (index.js and parse.js): the browsers that queries like
// `last 2 versions`, `> 0.5%` or `baseline widely available` select. See
// README.md for what is not ported.
import 'dart:convert';

import 'config.dart';
import 'data.dart';

export 'config.dart';

/// What is known about the versions of a browser.
final class BrowserVersions {
  BrowserVersions(this.name, {required this.versions, List<String>? released, this.releaseDates = const {}})
      : released = released ?? versions;

  final String name;

  /// All the versions, from old to new, with those to be released.
  final List<String> versions;
  final List<String> released;

  /// When each version was released (seconds since 1970), null if it was not.
  final Map<String, int?> releaseDates;

  /// Aliases to work with joined versions like `ios_saf 7.0-7.1`.
  late final Map<String, String> aliases = {
    for (final version in versions)
      if (version.contains('-'))
        for (final end in version.split('-')) end: version,
    if (name == 'firefox') 'esr': _firefoxEsr,
  };

  String? _resolve(String version) => versions.contains(version) ? version : aliases[version];

  String? normalize(String version) => _resolve(version) ?? (versions.length == 1 ? versions.single : null);
}

const String _firefoxEsr = '153';

/// The data of Can I Use.
final class BrowserData {
  BrowserData({required List<BrowserVersions> browsers, this.usage = const {}, this.features = const {}})
      : browsers = {for (final browser in browsers) browser.name: browser};

  /// The data in data.dart.
  static final BrowserData caniuse = _unpack();

  final Map<String, BrowserVersions> browsers;

  /// Percentages by place (`global`) and by browser (`ie 11`).
  final Map<String, Map<String, num?>> usage;

  /// Support of the features: the versions of each browser, with a `~` when it
  /// is partial.
  final Map<String, Map<String, Set<String>>> features;

  static BrowserData _unpack() {
    final browsers = <BrowserVersions>[];
    final usage = <String, num>{};
    for (final line in const LineSplitter().convert(browsersData)) {
      final [name, versionList, unreleased, usageList, dateList] = line.split('|');
      final versions = versionList.split(' ');
      final usages = usageList.split(' ');
      final dates = <String, int?>{};
      var days = 0;
      for (final (i, date) in dateList.split(' ').indexed) {
        dates[versions[i]] = date == '-' ? null : (days += int.parse(date)) * 86400;
      }
      browsers.add(BrowserVersions(name,
          versions: versions, released: versions.sublist(0, versions.length - int.parse(unreleased)), releaseDates: dates));
      for (final i in _propertyOrder(versions)) {
        usage['$name ${versions[i]}'] = i < usages.length && usages[i] != '' ? num.parse(usages[i]) : 0;
      }
    }
    return BrowserData(browsers: browsers, usage: {
      'global': usage
    }, features: {
      'es6-module': {
        for (final line in const LineSplitter().convert(es6ModuleData))
          if (line.split('|') case [final name, final versions]) name: versions.split(' ').toSet(),
      },
    });
  }

  /// The order of the properties of an object in JavaScript (integers first),
  /// which decides between versions with the same usage.
  static Iterable<int> _propertyOrder(List<String> versions) sync* {
    final integer = RegExp(r'^(?:0|[1-9]\d*)$');
    for (final integers in const [true, false]) {
      for (var i = 0; i < versions.length; i++) {
        if (integer.hasMatch(versions[i]) == integers) yield i;
      }
    }
  }
}

/// A part of a list of queries: `not ie 11`.
final class BrowserQuery {
  BrowserQuery(this.query, this.type, {required this.isNot, required this.and, required this.arguments});

  final String query;
  final BrowserQueryType type;
  final bool isNot;

  /// Whether it restricts the queries before it (`and`), instead of adding to
  /// them (`or`).
  final bool and;
  final List<String?> arguments;

  @override
  String toString() => '${type.name}$arguments${isNot ? ' not' : ''} ${and ? 'and' : 'or'}';
}

/// The kinds of queries, in the order in which they are tried.
enum BrowserQueryType {
  lastMajorVersions(r'^last\s+(\d+)\s+major\s+versions?$'),
  lastVersions(r'^last\s+(\d+)\s+versions?$'),
  // `last 2 node versions`, `maintained node versions`, `electron >= 10`...
  otherRuntime(r'^(?:last\s+\d+\s+|unreleased\s+|current\s+|maintained\s+)?(?:node|electron)(?:\W|$)'),
  lastBrowserMajorVersions(r'^last\s+(\d+)\s+(\w+)\s+major\s+versions?$'),
  lastBrowserVersions(r'^last\s+(\d+)\s+(\w+)\s+versions?$'),
  unreleasedVersions(r'^unreleased\s+versions$'),
  unreleasedBrowserVersions(r'^unreleased\s+(\w+)\s+versions?$'),
  lastYears(r'^last\s+((?:\d+\.)?\d+)\s+years?$'),
  since(r'^since\s+(\d+)(?:-(\d+)(?:-(\d+))?)?$'),
  baseline(r'^baseline\s+(?!\s)(?:(\d+)|(newly|widely)\s+(?!\s)available(?:\s+(?!\s)on\s+(?!\s)(\d{4}-\d{2}-\d{2}))?)?'
      r'(\s+(?!\s)with\s+(?!\s)downstream)?(\s+(?!\s)including\s+(?!\s)kaios)?$'),
  popularity(r'^(>=?|<=?)\s*(\d+|\d+\.\d+|\.\d+)%$'),
  popularityInMyStats(r'^(>=?|<=?)\s*(\d+|\d+\.\d+|\.\d+)%\s+in\s+my\s+stats$'),
  popularityInConfigStats(r'^(>=?|<=?)\s*(\d+|\d+\.\d+|\.\d+)%\s+in\s+(\S+)\s+stats$'),
  popularityInPlace(r'^(>=?|<=?)\s*(\d+|\d+\.\d+|\.\d+)%\s+in\s+((?:alt-)?\w\w)$'),
  cover(r'^cover\s+(\d+|\d+\.\d+|\.\d+)%$'),
  coverIn(r'^cover\s+(\d+|\d+\.\d+|\.\d+)%\s+in\s+(my\s+stats|(?:alt-)?\w\w)$'),
  coverConfig(r'^cover\s+(\d+|\d+\.\d+|\.\d+)%\s+in\s+(\S+)\s+stats$'),
  supports(r'^(?:(fully|partially)\s+)?supports\s+([\w-]+)$'),
  browserRange(r'^(\w+)\s+([\d.]+)\s*-\s*([\d.]+)$'),
  browserRay(r'^(\w+)\s*(>=?|<=?)\s*([\d.]+|esr)$'),
  firefoxEsr(r'^(?:firefox|ff|fx)\s+esr$'),
  operaMiniAll(r'(?:operamini|op_mini)\s+all'),
  phantomjs19(r'^phantomjs\s+1.9$'),
  phantomjs21(r'^phantomjs\s+2.1$'),
  browserVersion(r'^(\w+)\s+(tp|[\d.]+)$'),
  browserslistConfig(r'^browserslist\s+config$'),
  extendsConfig(r'^extends\s+(?!\s)(.+)$'),
  defaults(r'^defaults$'),
  dead(r'^dead$'),
  unknown(r'(?!)');

  const BrowserQueryType(this._source);

  final String _source;

  static final List<RegExp> _patterns = [
    for (final type in values) RegExp(type._source, caseSensitive: false),
  ];

  static final RegExp _not = RegExp(r'^not\s+(?!\s)', caseSensitive: false);

  static BrowserQuery _match(String query, {required bool and}) {
    final not = _not.firstMatch(query);
    final rest = not == null ? query : query.substring(not.end);
    for (final type in values) {
      if (_patterns[type.index].firstMatch(rest) case final match?) {
        return BrowserQuery(query, type, isNot: not != null, and: and, arguments: [
          for (var i = 1; i <= match.groupCount; i++) match[i],
        ]);
      }
    }
    return BrowserQuery(query, unknown, isNot: not != null, and: and, arguments: const []);
  }
}

final RegExp _composition = RegExp(r'\s+(and|or)\s+|,\s*', caseSensitive: false);
final RegExp _unfinished = RegExp(r'\S\s*(?:,|\s(?:and|or))\s*$', caseSensitive: false);

/// Separates the [queries] at `and`, `or` and commas.
///
/// A query that ends with one of them goes on in the next one.
List<BrowserQuery> parseBrowserQueries(Iterable<String> queries) {
  final result = <BrowserQuery>[];
  void parse(String block) {
    var start = 0;
    var and = false;
    for (final match in _composition.allMatches(block)) {
      if (match.start != 0) {
        result.add(BrowserQueryType._match(block.substring(start, match.start).trim(), and: and));
      }
      and = match[1]?.toLowerCase() == 'and';
      start = match.end;
    }
    result.add(BrowserQueryType._match(block.substring(start).trim(), and: and));
  }

  final pending = <String>[];
  for (final query in queries) {
    if (query.isEmpty) continue;
    pending.add(query);
    if (_unfinished.hasMatch(query)) continue;
    parse(pending.join('\n'));
    pending.clear();
  }
  if (pending.isNotEmpty) parse(pending.join('\n'));
  return result;
}

/// Finds the browsers that queries select.
final class Browserslist {
  /// [path] is where the search of `browserslist-stats.json` and of the
  /// configuration starts.
  Browserslist({
    BrowserData? data,
    this.defaults = const ['> 0.5%', 'last 2 versions', 'Firefox ESR', 'not dead'],
    this.ignoreUnknownVersions = false,
    DateTime? now,
    BrowserslistConfig? config,
    this.path = '.',
  })  : data = data ?? BrowserData.caniuse,
        _now = now ?? DateTime.now(),
        _config = config ?? BrowserslistConfig();

  final BrowserData data;

  /// What `defaults` means.
  final List<String> defaults;
  final bool ignoreUnknownVersions;
  final String path;
  final DateTime _now;
  final BrowserslistConfig _config;

  /// Whether the configuration is being resolved.
  bool _inConfig = false;

  static const Map<String, String> _aliases = {
    'fx': 'firefox',
    'ff': 'firefox',
    'ios': 'ios_saf',
    'explorer': 'ie',
    'blackberry': 'bb',
    'explorermobile': 'ie_mob',
    'operamini': 'op_mini',
    'operamobile': 'op_mob',
    'chromeandroid': 'and_chr',
    'firefoxandroid': 'and_ff',
    'ucandroid': 'and_uc',
    'qqandroid': 'and_qq',
  };

  /// The browsers that the [queries] select, as `<name> <version>`, sorted by
  /// name and from new to old. Throws a [BrowserslistError].
  List<String> resolve(Iterable<String> queries) {
    final found = _resolve(queries).toSet().toList();
    final keys = {
      for (final (i, browser) in found.indexed)
        browser: switch (browser.split(' ')) {
          [final name, final version, ...] => (name, _numbers(version.split('-').first), i),
          _ => (browser, const (0, 0, 0), i),
        },
    };
    return found
      ..sort((a, b) {
        final (nameA, versionA, indexA) = keys[a]!;
        final (nameB, versionB, indexB) = keys[b]!;
        final byName = nameA.compareTo(nameB);
        if (byName != 0) return byName;
        final byVersion = _compare(versionB, versionA);
        return byVersion != 0 ? byVersion : indexA - indexB;
      });
  }

  static (int, int, int) _numbers(String version) {
    // Safari TP comes after all the others.
    if (version == 'TP') return (1 << 30, 0, 0);
    final parts = version.split('.');
    int at(int i) => i < parts.length ? _int(parts[i]) ?? 0 : 0;
    return (at(0), at(1), at(2));
  }

  static int _compare((int, int, int) a, (int, int, int) b) =>
      a.$1 != b.$1 ? a.$1 - b.$1 : (a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3);

  List<String> _resolve(Iterable<String> queries) {
    var result = <String>[];
    for (final (index, query) in parseBrowserQueries(queries).indexed) {
      if (query.isNot && index == 0) {
        throw BrowserslistError('Write any browsers query (for instance, `defaults`) before `${query.query}`');
      }
      final selected = _select(query).map((browser) {
        final [name, version] = browser.split(' ');
        return version == '0' ? '$name ${_browser(name)!.versions.first}' : browser;
      });
      if (!query.isNot && !query.and) {
        result.addAll(selected);
      } else {
        final filter = selected.toSet();
        result = [
          for (final browser in result)
            if (filter.contains(browser) != query.isNot) browser,
        ];
      }
    }
    return result;
  }

  Iterable<String> _select(BrowserQuery query) {
    final args = query.arguments;
    switch (query.type) {
      case BrowserQueryType.lastMajorVersions:
        final count = int.parse(args[0]!);
        return data.browsers.values.expand((browser) => _jump(browser, _lastMajor(browser.released, count), count));
      case BrowserQueryType.lastVersions:
        final count = int.parse(args[0]!);
        return data.browsers.values.expand((browser) => _jump(browser, _last(browser.released, count), count));
      case BrowserQueryType.lastBrowserMajorVersions:
        final browser = _named(args[1]!), count = int.parse(args[0]!);
        return _jump(browser, _lastMajor(browser.released, count), count);
      case BrowserQueryType.lastBrowserVersions:
        final browser = _named(args[1]!), count = int.parse(args[0]!);
        return _jump(browser, _last(browser.released, count), count);
      case BrowserQueryType.unreleasedVersions:
        return data.browsers.values.expand(_unreleased);
      case BrowserQueryType.unreleasedBrowserVersions:
        return _unreleased(_named(args[0]!));
      case BrowserQueryType.lastYears:
        const year = 365.259641 * 24 * 60 * 60;
        return _since(_now.millisecondsSinceEpoch / 1000 - year * double.parse(args[0]!));
      case BrowserQueryType.since:
        int at(int i) => int.parse(args[i] ?? '1');
        return _since(DateTime.utc(at(0), at(1), at(2)).millisecondsSinceEpoch / 1000);
      case BrowserQueryType.baseline:
        return _baseline(args);
      case BrowserQueryType.popularity:
        return _byUsage(data.usage['global']!, args);
      case BrowserQueryType.popularityInMyStats:
        return _byUsage(_myStats, args);
      case BrowserQueryType.popularityInPlace:
        return _byUsage(_placeUsage(args[2]!), args);
      case BrowserQueryType.cover:
        return _cover(data.usage['global']!, args[0]!);
      case BrowserQueryType.coverIn:
        final place = args[1]!;
        return _cover(place.length > 6 ? _myStats : _placeUsage(place), args[0]!);
      case BrowserQueryType.supports:
        final support = data.features[args[1]];
        if (support == null) {
          // TODO(styles): the data of the other features of Can I Use.
          throw BrowserslistError('`${query.query}` is not supported: ngx only has the data of '
              '${data.features.keys.map((name) => '`$name`').join(', ')}.');
        }
        final partial = args[0]?.toLowerCase() != 'fully';
        return [
          for (final MapEntry(key: name, value: versions) in support.entries)
            for (final version in data.browsers[name]!.versions)
              if (versions.contains(version) || (partial && versions.contains('~$version'))) '$name $version',
        ];
      case BrowserQueryType.browserRange:
        final browser = _named(args[0]!);
        final from = _float(browser.normalize(args[1]!) ?? args[1]!);
        final to = _float(browser.normalize(args[2]!) ?? args[2]!);
        return [
          for (final v in browser.released)
            if (_lastFloat(v) >= from && _float(v) <= to) '${browser.name} $v',
        ];
      case BrowserQueryType.browserRay:
        final browser = _named(args[0]!);
        var version = args[2]!;
        if (version.toLowerCase() == 'esr') {
          version = browser.aliases['esr'] ?? (throw BrowserslistError('Unknown version $version of ${args[0]}'));
        }
        final bound = _float(version);
        final last = _lastFloat(version);
        final matches = switch (args[1]!) {
          '>' => (String v) => _lastFloat(v) > last,
          '>=' => (String v) => _lastFloat(v) >= last,
          '<' => (String v) => _float(v) < bound,
          _ => (String v) => _float(v) <= bound,
        };
        return browser.released.where(matches).map((v) => '${browser.name} $v');
      case BrowserQueryType.firefoxEsr:
        return const ['firefox $_firefoxEsr'];
      case BrowserQueryType.operaMiniAll:
        return const ['op_mini all'];
      case BrowserQueryType.phantomjs19:
        return const ['safari 5'];
      case BrowserQueryType.phantomjs21:
        return const ['safari 6'];
      case BrowserQueryType.browserVersion:
        final browser = _named(args[0]!);
        var version = args[1]!;
        if (version.toLowerCase() == 'tp') version = 'TP';
        final known = browser.normalize(version) ??
            browser.normalize(
                version.contains('.') ? version.replaceFirst(RegExp(r'\.0$'), '') : '$version.0');
        if (known != null) return ['${browser.name} $known'];
        if (ignoreUnknownVersions) return const [];
        throw BrowserslistError('Unknown version $version of ${args[0]}');
      case BrowserQueryType.browserslistConfig:
        if (_inConfig) throw BrowserslistError('`${query.query}` is in the configuration itself.');
        _inConfig = true;
        try {
          return resolve(_config.load(path) ?? defaults);
        } finally {
          _inConfig = false;
        }
      case BrowserQueryType.defaults:
        return _resolve(defaults);
      case BrowserQueryType.dead:
        return _resolve(const ['Baidu >= 0', 'ie <= 11', 'ie_mob <= 11', 'bb <= 10', 'op_mob <= 12.1', 'samsung 4']);
      case BrowserQueryType.otherRuntime:
        throw BrowserslistError('`${query.query}` is not supported: ngx has no data of Node.js and Electron.');
      case BrowserQueryType.extendsConfig ||
            BrowserQueryType.popularityInConfigStats ||
            BrowserQueryType.coverConfig:
        // TODO(styles): the configurations shared as npm packages, when they
        // are data and not JavaScript code.
        throw BrowserslistError('`${query.query}` is not supported: ngx does not run the JavaScript of shared '
            'configurations. Write their queries in the configuration of the project.');
      case BrowserQueryType.unknown:
        if (_browser(query.query) != null) {
          throw BrowserslistError('Specify versions in Browserslist query for browser ${query.query}');
        }
        throw BrowserslistError('Unknown browser query `${query.query}`. '
            'Maybe you are using old Browserslist or made typo in query.');
    }
  }

  BrowserVersions? _browser(String name) {
    final lower = name.toLowerCase();
    return data.browsers[_aliases[lower] ?? lower];
  }

  BrowserVersions _named(String name) => _browser(name) ?? (throw BrowserslistError('Unknown browser $name'));

  static Iterable<String> _unreleased(BrowserVersions browser) =>
      browser.versions.where((v) => !browser.released.contains(v)).map((v) => '${browser.name} $v');

  /// The last [count] items, and all of them for 0 (like `slice(-0)`).
  static List<String> _last(List<String> list, int count) =>
      count == 0 || count >= list.length ? list : list.sublist(list.length - count);

  static List<String> _lastMajor(List<String> released, int count) {
    final majors = {for (final version in released) _int(version)}.toList();
    final at = majors.length - count;
    final minimum = at >= 0 && at < majors.length ? majors[at] ?? 0 : 0;
    if (minimum == 0) return released;
    var start = released.length;
    while (start > 0 && (_int(released[start - 1]) ?? minimum) >= minimum) {
      start--;
    }
    return released.sublist(start);
  }

  /// Adjusts the last [count] versions of some mobile browsers, where the data
  /// jumps from a legacy version to the latest one.
  Iterable<String> _jump(BrowserVersions browser, List<String> versions, int count) {
    final int jump;
    switch (browser.name) {
      case 'android':
        final chrome = data.browsers['chrome']!.released;
        jump = chrome.length - chrome.indexOf('37');
      case 'op_mob':
        jump = _int(browser.released.last)! - 14 + 1;
      default:
        return versions.map((v) => '${browser.name} $v');
    }
    return _last(versions, count <= jump ? 1 : count + 1 - jump).map((v) => '${browser.name} $v');
  }

  Iterable<String> _since(double seconds) => [
        for (final browser in data.browsers.values)
          for (final MapEntry(key: version, value: date) in browser.releaseDates.entries)
            if (date != null && date >= seconds) '${browser.name} $version',
      ];

  static Iterable<String> _byUsage(Map<String, num?> usage, List<String?> args) {
    final popularity = double.parse(args[1]!);
    return [
      for (final MapEntry(key: browser, value: percentage) in usage.entries)
        if (percentage != null &&
            switch (args[0]!) {
              '<' => percentage < popularity,
              '<=' => percentage <= popularity,
              '>' => percentage > popularity,
              _ => percentage >= popularity,
            })
          browser,
    ];
  }

  static Iterable<String> _cover(Map<String, num?> usage, String percentage) {
    final coverage = double.parse(percentage);
    final browsers = [
      for (final (i, MapEntry(key: browser, value: usage)) in usage.entries.indexed) (i, browser, usage ?? 0),
    ]..sort((a, b) => a.$3 == b.$3 ? a.$1 - b.$1 : b.$3.compareTo(a.$3));
    num covered = 0;
    final result = <String>[];
    for (final (_, browser, usage) in browsers) {
      if (usage == 0) break;
      covered += usage;
      result.add(browser);
      if (covered >= coverage) break;
    }
    return result;
  }

  Map<String, num?> _placeUsage(String place) {
    final name = place.length == 2 ? place.toUpperCase() : place.toLowerCase();
    // TODO(styles): the usage by region (2 MB in caniuse-lite).
    return data.usage[name] ??
        (throw BrowserslistError('The usage in `$place` is not supported: ngx only has the global one. '
            'Use `browserslist-stats.json` and `in my stats`.'));
  }

  late final Map<String, num?> _myStats =
      _config.stats(path, data.browsers) ?? (throw BrowserslistError('Custom usage statistics was not provided'));

  /// The first versions that have the features of Baseline, at some date.
  Iterable<String> _baseline(List<String?> args) {
    final [year, availability, date, downstream, kaios] = args;
    final now = _now.toUtc();
    DateTime at;
    if (year != null) {
      at = DateTime.utc(int.parse(year), 12, 31);
    } else if (availability?.toLowerCase() == 'newly') {
      if (date != null) {
        throw BrowserslistError('Using newly available with a date is not supported, please use "widely available on '
            'YYYY-MM-DD" and add 30 months to the date you specified.');
      }
      at = now;
    } else {
      // 30 months after all the browsers had them.
      final from = date == null ? now : DateTime.tryParse('${date}T00:00:00Z');
      if (from == null) throw BrowserslistError('Invalid date $date');
      at = DateTime.utc(from.year, from.month - 30, from.day, from.hour, from.minute, from.second);
    }
    if (at.year < 2002) {
      throw BrowserslistError(
          'None of the browsers in the core set were released before 2002.  Please use a date after 2002.');
    }
    if (at.year > now.year) {
      throw BrowserslistError('There are no browser versions compatible with Baseline in the future');
    }
    const core = {'chrome', 'and_chr', 'edge', 'firefox', 'and_ff', 'safari', 'ios_saf'};
    final day = at.toIso8601String().substring(0, 10);
    final queries = <String>[];
    for (final line in const LineSplitter().convert(baselineData)) {
      final [name, ...changes] = line.split('|');
      if (!core.contains(name) && (name == 'kaios' ? kaios == null : downstream == null)) continue;
      // All of them before Baseline.
      var version = day.compareTo('2015-07-29') < 0 ? '0' : null;
      for (final change in changes) {
        final [from, first] = change.split(' ');
        if (from.compareTo(day) > 0) break;
        version = first;
      }
      if (version != null) queries.add('$name >= $version');
    }
    return _resolve(queries);
  }

  static final RegExp _leadingInt = RegExp(r'^\d+');
  static final RegExp _leadingFloat = RegExp(r'^(?:\d+\.?\d*|\.\d+)');

  /// `parseInt`, and null for `NaN`.
  static int? _int(String text) => switch (_leadingInt.stringMatch(text)) { final s? => int.parse(s), null => null };

  /// `parseFloat`.
  static double _float(String text) {
    final number = _leadingFloat.stringMatch(text);
    if (number == null) return double.nan;
    return double.parse(number.endsWith('.') ? number.substring(0, number.length - 1) : number);
  }

  /// The end of a range of versions (`15.6-15.8`).
  static double _lastFloat(String version) {
    final dash = version.indexOf('-');
    return _float(dash < 0 || dash == version.length - 1 ? version : version.substring(dash + 1));
  }
}
