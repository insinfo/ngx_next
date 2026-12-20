// Port of browserslist (node.js): the search and the syntax of its
// configuration.
import 'dart:convert';
import 'dart:io';

import '../path/path.dart' as p;
import 'browserslist.dart' show BrowserVersions;

/// An error in a query or in the configuration.
final class BrowserslistError extends FormatException {
  const BrowserslistError(super.message);

  @override
  String toString() => 'BrowserslistError: $message';
}

/// The queries of a configuration, by environment (`defaults` for the others).
typedef BrowserslistSections = Map<String, List<String>>;

/// Finds the configuration of a project: `.browserslistrc`, `browserslist` or
/// the `browserslist` key of package.json, in its directory or in the closest
/// parent that has one.
final class BrowserslistConfig {
  BrowserslistConfig({Map<String, String>? environment, this.onWarning})
      : _environment = environment ?? Platform.environment;

  final Map<String, String> _environment;
  final void Function(String message)? onWarning;

  static const String _format = 'Browserslist config should be a string or an array of strings with browser queries';
  static final RegExp _section = RegExp(r'^\s*\[(.+)]\s*$');

  /// The value of an environment variable, null if it is empty.
  String? _variable(String name) => switch (_environment[name]) { '' => null, final value => value };

  /// The queries for the project at [path]: those of the environment variable
  /// `BROWSERSLIST`, or of the configuration (the file in
  /// `BROWSERSLIST_CONFIG`, or the one found from [path]). Null when there are
  /// none.
  ///
  /// The environment is `BROWSERSLIST_ENV`, `NODE_ENV` or `production`.
  List<String>? load(String path) {
    if (_variable('BROWSERSLIST') case final queries?) return [queries];
    final file = _variable('BROWSERSLIST_CONFIG') ?? findFile(path);
    final sections = file == null ? null : read(file);
    if (sections == null) return null;
    final environment = _variable('BROWSERSLIST_ENV') ?? _variable('NODE_ENV') ?? 'production';
    final queries = sections[environment] ?? sections['defaults'];
    // An empty string is no configuration, but an empty list is.
    return queries != null && queries.length == 1 && queries.single.isEmpty ? null : queries;
  }

  /// The queries in [file].
  BrowserslistSections? read(String file) {
    if (p.basename(file) == 'package.json') return _readPackage(file);
    if (!FileSystemEntity.isFileSync(file)) throw BrowserslistError("Can't read $file config");
    return parse(File(file).readAsStringSync());
  }

  /// The configuration for [from], a directory or a file.
  String? findFile(String from) => _eachParent(from, (directory) {
        final config = p.join(directory, 'browserslist');
        final rc = p.join(directory, '.browserslistrc');
        final package = p.join(directory, 'package.json');
        BrowserslistSections? inPackage;
        if (FileSystemEntity.isFileSync(package)) {
          try {
            inPackage = _readPackage(package);
          } on BrowserslistError {
            rethrow;
          } on FormatException {
            onWarning?.call('Could not parse $package. Ignoring it.');
          } on FileSystemException {
            onWarning?.call('Could not read $package. Ignoring it.');
          }
        }
        final hasConfig = _checkTypo(config);
        final hasRc = _checkTypo(rc);
        if (hasConfig && inPackage != null) {
          throw BrowserslistError('$directory contains both browserslist and package.json with browsers');
        }
        if (hasRc && inPackage != null) {
          throw BrowserslistError('$directory contains both .browserslistrc and package.json with browsers');
        }
        if (hasConfig && hasRc) throw BrowserslistError('$directory contains both .browserslistrc and browserslist');
        if (hasConfig) return config;
        if (hasRc) return rc;
        return inPackage == null ? null : package;
      });

  /// Whether [file] exists; throws when there is a misspelled one instead.
  static bool _checkTypo(String file) {
    if (FileSystemEntity.isFileSync(file)) return true;
    final name = p.basename(file);
    final typo = name.replaceFirst('browserslist', 'browserlist');
    final directory = p.dirname(file);
    if (FileSystemEntity.isFileSync(p.join(directory, typo))) {
      throw BrowserslistError('`$typo` instead of `$name` in $directory');
    }
    return false;
  }

  String? _eachParent(String from, String? Function(String directory) find) {
    final root = switch (_variable('BROWSERSLIST_ROOT_PATH')) { final path? => p.normalize(p.absolute(path)), null => null };
    var path = p.normalize(p.absolute(from));
    while (root == null || p.equals(root, path) || p.isWithin(root, path)) {
      if (FileSystemEntity.isDirectorySync(path)) {
        if (find(path) case final file?) return file;
      }
      final parent = p.dirname(path);
      if (parent == path) break;
      path = parent;
    }
    return null;
  }

  static BrowserslistSections? _readPackage(String file) {
    var text = File(file).readAsStringSync();
    if (text.startsWith(String.fromCharCode(0xfeff))) text = text.substring(1);
    if (!text.contains('"browserslist"') && !text.contains('"browserlist"')) return null;
    final json = jsonDecode(text);
    if (json is! Map<String, Object?>) return null;
    final value = json['browserslist'];
    if (value == null) {
      if (json['browserlist'] != null) throw BrowserslistError('`browserlist` key instead of `browserslist` in $file');
      return null;
    }
    List<String> queries(Object? value) => switch (value) {
          final String query => [query],
          final List<Object?> list when list.every((e) => e is String) => list.cast<String>(),
          _ => throw const BrowserslistError(_format),
        };
    return value is Map<String, Object?>
        ? {for (final MapEntry(:key, :value) in value.entries) key: queries(value)}
        : {'defaults': queries(value)};
  }

  /// Parses a `.browserslistrc`: a query per line, `#` comments and sections
  /// for environments (`[production staging]`).
  static BrowserslistSections parse(String text) {
    final result = <String, List<String>>{'defaults': []};
    var sections = const ['defaults'];
    for (final part in text.replaceAll(RegExp('#[^\n]*'), '').split(RegExp('[\n,]'))) {
      final line = part.trim();
      if (line.isEmpty) continue;
      final section = _section.firstMatch(line);
      if (section == null) {
        for (final name in sections) {
          result[name]!.add(line);
        }
        continue;
      }
      sections = section[1]!.trim().split(' ');
      for (final name in sections) {
        if (result.containsKey(name)) throw BrowserslistError('Duplicate section $name in Browserslist config');
        result[name] = [];
      }
    }
    return result;
  }

  /// The usage statistics of the project: the file in `BROWSERSLIST_STATS`, or
  /// the `browserslist-stats.json` found from [path].
  Map<String, num?>? stats(String path, Map<String, BrowserVersions> browsers) {
    final file = _variable('BROWSERSLIST_STATS') ??
        _eachParent(path, (directory) {
          final file = p.join(directory, 'browserslist-stats.json');
          return FileSystemEntity.isFileSync(file) ? file : null;
        });
    if (file == null) return null;
    try {
      var json = jsonDecode(File(file).readAsStringSync()) as Map<String, Object?>;
      json = json['dataByBrowser'] as Map<String, Object?>? ?? json;
      return {
        for (final MapEntry(key: name, :value) in json.entries)
          if ((value! as Map<String, Object?>).cast<String, num?>() case final usage)
            if (browsers[name]?.versions case [final version] when usage.length == 1)
              '$name $version': usage.values.single
            else
              for (final MapEntry(key: version, :value) in usage.entries) '$name $version': value,
      };
    } on Object {
      throw BrowserslistError("Can't read $file");
    }
  }
}
