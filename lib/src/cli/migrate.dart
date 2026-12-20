// `ngx migrate --from=ngdart`: mechanically moves a package from AngularDart
// (ngdart, ngrouter, ngforms, ngtest and their ngx_dart, ngx_router,
// ngx_forms, ngx_test forks) to ngx_next's AngularDart compatibility layer
// (package:ngx_next/compat/...), see doc/migrating_from_angulardart.md.
//
// It rewrites the URIs of the `import` / `export` directives of the
// package's Dart files (found with the in-tree Dart scanner the compiler
// uses, so strings and comments are never touched), replaces the AngularDart
// and build_runner dependencies of pubspec.yaml with ngx_next, removes
// build.yaml (only build_runner reads it), and reports what it could not
// migrate. Running it again changes nothing.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../compiler/dart_scanner/dart_scanner.dart';
import 'paths.dart';

const String migrateUsage = '''
Usage: ngx migrate --from=ngdart [options]
       ngx migrate change-detection-eager [options]   (ngx migrate change-detection-eager --help)

Moves a package from AngularDart (ngdart, ngrouter, ngforms, ngtest, or the
ngx_dart, ngx_router, ngx_forms, ngx_test forks) to ngx_next's AngularDart
compatibility layer:
  * rewrites `package:ngdart/...` imports and exports (and those of the other
    packages) to `package:ngx_next/compat/...`;
  * replaces the AngularDart, ngcompiler, build_runner, build_web_compilers,
    build_test and sass_builder dependencies of pubspec.yaml with ngx_next;
  * removes build.yaml, which only build_runner reads;
  * reports what it could not migrate.
Running it again changes nothing.

Options:
  --from <ngdart>   The framework migrated from (required): ngdart, for the
                    whole AngularDart family above.
  --root <dir>      Package root (default: current directory).
  --dry-run         Print the changes without writing them.
  --path <dir>      Depend on ngx_next at this local path
                    (default: the ngx_next package running this command).
  --git <url>       Depend on ngx_next from this git repository instead.
  --ref <ref>       Git branch, tag or commit (with --git).
  --version <c>     Depend on this version constraint of ngx_next instead.
''';

/// The AngularDart packages the compatibility layer replaces, by name: the
/// directory of their replacement under `package:ngx_next/compat/`.
const Map<String, String> compatPackages = {
  'ngdart': 'ngdart',
  'ngx_dart': 'ngx_dart',
  'ngforms': 'ngforms',
  'ngx_forms': 'ngx_forms',
  'ngrouter': 'ngrouter',
  'ngx_router': 'ngx_router',
  'ngtest': 'ngtest',
  'ngx_test': 'ngx_test',
};

/// The libraries (paths under `lib/`) of each package of [compatPackages]
/// that the compatibility layer provides, at the same path under
/// `lib/compat/<package>/` (test/cli/migrate_test.dart checks this table
/// against lib/compat).
const Map<String, Set<String>> compatLibraries = {
  'ngdart': {'angular.dart', 'di.dart', 'security.dart', 'src/security/dom_sanitization_service.dart'},
  'ngx_dart': {'angular.dart', 'di.dart', 'security.dart', 'src/security/dom_sanitization_service.dart'},
  'ngforms': {
    'angular_forms.dart',
    'ngforms.dart',
    'src/directives/control_value_accessor.dart',
    'src/directives/radio_control_value_accessor.dart',
  },
  'ngx_forms': {
    'angular_forms.dart',
    'ngx_forms.dart',
    'src/directives/control_value_accessor.dart',
    'src/directives/radio_control_value_accessor.dart',
  },
  'ngrouter': {'angular_router.dart', 'ngrouter.dart', 'testing.dart'},
  'ngx_router': {'angular_router.dart', 'ngx_router.dart', 'testing.dart'},
  'ngtest': {'angular_test.dart', 'compatibility.dart', 'ngtest.dart'},
  'ngx_test': {'angular_test.dart', 'compatibility.dart', 'ngx_test.dart'},
};

/// The dependencies replaced by ngx_next: the AngularDart packages, their
/// compilers and the build_runner packages.
const Set<String> removedDependencies = {
  ...{'ngdart', 'ngx_dart', 'ngforms', 'ngx_forms', 'ngrouter', 'ngx_router', 'ngtest', 'ngx_test'},
  'ngcompiler',
  'ngx_compiler',
  'ngast',
  'ngx_ast',
  'build_runner',
  'build_web_compilers',
  'build_test',
  'sass_builder',
};

/// The rewritten URI of an `import` / `export` of [uri], or null when [uri]
/// is not an AngularDart library. `problem` is set for AngularDart libraries
/// the compatibility layer does not provide.
({String? uri, String? problem})? rewriteAngularDartUri(String uri) {
  if (!uri.startsWith('package:')) return null;
  final slash = uri.indexOf('/');
  if (slash < 0) return null;
  final package = uri.substring('package:'.length, slash);
  final compat = compatPackages[package];
  if (compat == null) return null;
  final path = uri.substring(slash + 1);
  if (compatLibraries[package]!.contains(path)) return (uri: 'package:ngx_next/compat/$compat/$path', problem: null);
  return (
    uri: null,
    problem: '$uri is not provided by the compatibility layer (package:ngx_next/compat/$compat/ has '
        '${(compatLibraries[package]!.toList()..sort()).join(', ')})',
  );
}

/// Something the migration could not do.
class MigrationIssue {
  MigrationIssue(this.path, this.line, this.message);

  /// The file, relative to the package root (`/` separators).
  final String path;

  /// 1-based, or null for the whole file.
  final int? line;
  final String message;

  @override
  String toString() => '${line == null ? path : '$path:$line'}: $message';
}

/// The new content of a file and what changed in it.
class FileChange {
  FileChange(this.path, this.content, this.changes);

  /// Relative to the package root (`/` separators).
  final String path;

  /// The new content, or null to delete the file.
  final String? content;

  /// One line per change.
  final List<String> changes;
}

/// The result of [planMigration].
class MigrationPlan {
  final List<FileChange> files = [];
  final List<MigrationIssue> issues = [];

  /// Notes on what to do next.
  final List<String> notes = [];

  bool get hasChanges => files.isNotEmpty;

  /// A human-readable summary.
  String summary({required bool dryRun}) {
    final b = StringBuffer();
    if (files.isEmpty) {
      b.writeln('ngx migrate: nothing to change.');
    } else {
      b.writeln('ngx migrate: ${dryRun ? 'would change' : 'changed'} ${files.length} '
          '${files.length == 1 ? 'file' : 'files'}:');
      for (final f in files) {
        b.writeln('  ${f.content == null ? 'delete' : 'update'} ${f.path}');
        for (final c in f.changes) {
          b.writeln('    $c');
        }
      }
    }
    if (issues.isNotEmpty) {
      b.writeln('');
      b.writeln('Not migrated (${issues.length}):');
      for (final i in issues) {
        b.writeln('  $i');
      }
    }
    if (notes.isNotEmpty) {
      b.writeln('');
      b.writeln('Next steps:');
      for (final n in notes) {
        b.writeln('  * $n');
      }
    }
    return b.toString();
  }
}

/// Rewrites the AngularDart `import` / `export` URIs of the Dart [source]
/// (the file [path], for [issues]). Returns the new source and one line per
/// rewritten URI.
(String, List<String>) rewriteDartSource(String source, String path, List<MigrationIssue> issues) {
  final DartLibraryInfo info;
  final TokenStream tokens;
  try {
    tokens = tokenize(source);
    info = DartParser(tokens).parse();
  } on Object catch (e) {
    issues.add(MigrationIssue(path, null, 'not scanned: $e'));
    return (source, const []);
  }
  final edits = <(int, int, String)>[];
  final changes = <String>[];
  var t = 0;
  for (final d in info.directives) {
    if (d.kind != DartDirectiveKind.import && d.kind != DartDirectiveKind.export) continue;
    // The directive's URI strings: its URI and those of its configurations.
    while (t < tokens.length && tokens.starts[t] < d.offset) {
      t++;
    }
    for (var i = t; i < tokens.length && tokens.starts[i] < d.end; i++) {
      if (tokens.kinds[i] != TokenKind.string) continue;
      final literal = tokens.lexeme(i);
      final value = _simpleStringValue(literal);
      if (value == null) continue;
      final rewrite = rewriteAngularDartUri(value);
      if (rewrite == null) continue;
      final newUri = rewrite.uri;
      if (newUri == null) {
        issues.add(MigrationIssue(path, _lineOf(source, tokens.starts[i]), rewrite.problem!));
        continue;
      }
      final quote = literal.startsWith('r') ? literal.substring(1, 2) : literal.substring(0, 1);
      edits.add((tokens.starts[i], tokens.ends[i], '$quote$newUri$quote'));
      changes.add('$value -> $newUri');
    }
  }
  if (edits.isEmpty) return (source, changes);
  final b = StringBuffer();
  var last = 0;
  for (final (start, end, text) in edits) {
    b
      ..write(source.substring(last, start))
      ..write(text);
    last = end;
  }
  b.write(source.substring(last));
  return (b.toString(), changes);
}

/// The value of a string literal without interpolations or escapes (as
/// directive URIs are), or null.
String? _simpleStringValue(String literal) {
  var s = literal;
  if (s.startsWith('r')) s = s.substring(1);
  for (final q in const ["'''", '"""', "'", '"']) {
    if (s.length >= 2 * q.length && s.startsWith(q) && s.endsWith(q)) {
      final v = s.substring(q.length, s.length - q.length);
      if (v.contains(r'$') || v.contains(r'\')) return null;
      return v;
    }
  }
  return null;
}

int _lineOf(String source, int offset) => '\n'.allMatches(source.substring(0, offset)).length + 1;

/// The result of [rewritePubspec].
class PubspecRewrite {
  PubspecRewrite(this.content, this.changes);
  final String content;
  final List<String> changes;
}

/// Replaces the [removedDependencies] of the pubspec [content] with ngx_next
/// ([ngxNextEntry]: the lines of its `dependencies:` entry, indented by two
/// spaces) and, when [addTest], adds package:test to `dev_dependencies:`.
/// The other lines (comments included) are kept as they are.
PubspecRewrite rewritePubspec(String content, {required String ngxNextEntry, bool addTest = false}) {
  final eol = content.contains('\r\n') ? '\r\n' : '\n';
  final lines = content.split(eol);
  final changes = <String>[];
  final out = <String>[];
  String? section;
  var hasNgxNext = false;
  var hasTest = false;
  // Index in [out] after the last entry of `dependencies:` / of
  // `dev_dependencies:` (where entries are added).
  int? depsEnd;
  int? devDepsEnd;
  int? entryIndent;
  var skipping = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    final indent = line.length - trimmed.length;
    final blankOrComment = trimmed.isEmpty || trimmed.startsWith('#');
    if (indent == 0 && !blankOrComment) {
      // A top-level key.
      skipping = false;
      entryIndent = null;
      final m = RegExp(r'^([A-Za-z_][\w-]*)\s*:').firstMatch(line);
      section = m?.group(1);
      out.add(line);
      if (section == 'dependencies') depsEnd = out.length;
      if (section == 'dev_dependencies') devDepsEnd = out.length;
      continue;
    }
    final inDeps = section == 'dependencies' || section == 'dev_dependencies' || section == 'dependency_overrides';
    if (!inDeps) {
      out.add(line);
      continue;
    }
    if (!blankOrComment) {
      entryIndent ??= indent;
      if (indent <= entryIndent) {
        // A dependency entry.
        final m = RegExp(r'^\s*([A-Za-z_][\w]*)\s*:').firstMatch(line);
        final name = m?.group(1);
        skipping = name != null && removedDependencies.contains(name);
        if (skipping) {
          changes.add('remove $section: $name');
          continue;
        }
        if (name == 'ngx_next' && section != 'dependency_overrides') hasNgxNext = true;
        if (name == 'test' && section != 'dependency_overrides') hasTest = true;
        out.add(line);
        if (section == 'dependencies') depsEnd = out.length;
        if (section == 'dev_dependencies') devDepsEnd = out.length;
        continue;
      }
      // A nested line of the current entry.
      if (skipping) continue;
      out.add(line);
      if (section == 'dependencies') depsEnd = out.length;
      if (section == 'dev_dependencies') devDepsEnd = out.length;
      continue;
    }
    // Blank lines and comments: those more indented than the entries belong
    // to the entry being removed.
    if (skipping && trimmed.isNotEmpty && entryIndent != null && indent > entryIndent) continue;
    out.add(line);
  }
  if (!hasNgxNext) {
    final entry = ngxNextEntry.split('\n');
    if (depsEnd == null) {
      // No `dependencies:` section: add one before `dev_dependencies:`, or
      // at the end.
      final at = devDepsEnd == null ? out.length : _sectionStart(out, 'dev_dependencies');
      out.insertAll(at, ['dependencies:', ...entry, '']);
      if (devDepsEnd != null && at <= devDepsEnd) devDepsEnd += entry.length + 2;
    } else {
      out.insertAll(depsEnd, entry);
      if (devDepsEnd != null && depsEnd <= devDepsEnd) devDepsEnd += entry.length;
    }
    changes.add('add dependencies: ngx_next');
  }
  if (addTest && !hasTest) {
    if (devDepsEnd == null) {
      if (out.isNotEmpty && out.last.trim().isEmpty) out.removeLast();
      out.addAll(['', 'dev_dependencies:', '  test: ^1.25.0', '']);
    } else {
      out.insert(devDepsEnd, '  test: ^1.25.0');
    }
    changes.add('add dev_dependencies: test');
  }
  return PubspecRewrite(changes.isEmpty ? content : out.join(eol), changes);
}

int _sectionStart(List<String> lines, String section) {
  for (var i = 0; i < lines.length; i++) {
    if (RegExp('^$section\\s*:').hasMatch(lines[i])) return i;
  }
  return lines.length;
}

/// Directories never migrated (generated or not part of the sources).
const Set<String> _skippedDirectories = {'.dart_tool', '.git', 'build', 'node_modules', '.pub-cache', '.pub'};

/// Plans the migration of the package at [root], and of the packages nested
/// in it that use AngularDart (an `example/` package, ...): the changed
/// files, the issues and the next steps. [ngxNextEntry] is the pubspec entry
/// of ngx_next (see [rewritePubspec]).
MigrationPlan planMigration(Directory root, {required String ngxNextEntry}) {
  final plan = MigrationPlan();
  root = _normalized(root);
  final rootPath = root.path;
  String relative(String path) => path == rootPath ? '' : toPosixPath(path.substring(rootPath.length + 1));

  final packages = [root];
  for (final nested in _nestedPackages(root)) {
    final pubspec = File('${nested.path}/pubspec.yaml').readAsStringSync();
    final names = [..._dependencyNames(pubspec, 'dependencies'), ..._dependencyNames(pubspec, 'dev_dependencies')];
    if (names.any((n) => compatPackages.containsKey(n) || n == 'ngx_next')) packages.add(nested);
  }
  final packageDirs = {for (final p in packages) p.path};

  for (final package in packages) {
    final prefix = package == root ? '' : '${relative(package.path)}/';

    // Dart sources.
    var hasTests = false;
    for (final file in _dartFiles(package, isRoot: true)) {
      final path = relative(file.path);
      if (path.startsWith('${prefix}test/')) hasTests = true;
      if (path.endsWith('.ngx.dart') || path.endsWith('.template.dart')) continue;
      final source = file.readAsStringSync();
      final (rewritten, changes) = rewriteDartSource(source, path, plan.issues);
      if (changes.isNotEmpty) plan.files.add(FileChange(path, rewritten, changes));
    }

    // pubspec.yaml.
    final pubspec = File('${package.path}/pubspec.yaml');
    if (!pubspec.existsSync()) {
      plan.issues.add(MigrationIssue('${prefix}pubspec.yaml', null, 'not found: is ${root.path} a package root?'));
    } else {
      final content = pubspec.readAsStringSync();
      if (RegExp(r'^(dependencies|dev_dependencies)\s*:\s*\{', multiLine: true).hasMatch(content)) {
        plan.issues.add(
            MigrationIssue('${prefix}pubspec.yaml', null, 'flow-style dependency maps are not rewritten; edit them by hand'));
      } else {
        final r = rewritePubspec(content, ngxNextEntry: ngxNextEntry, addTest: hasTests);
        if (r.changes.isNotEmpty) plan.files.add(FileChange('${prefix}pubspec.yaml', r.content, r.changes));
      }
    }

    // build.yaml: only build_runner reads it.
    final buildYaml = File('${package.path}/build.yaml');
    if (buildYaml.existsSync()) {
      final content = buildYaml.readAsStringSync();
      plan.files.add(FileChange('${prefix}build.yaml', null, ['remove: only build_runner reads it']));
      for (final note in _buildYamlNotes(content)) {
        plan.issues.add(MigrationIssue('${prefix}build.yaml', null, note));
      }
    }

    // Dependencies that themselves use AngularDart (but are not migrated
    // now).
    for (final (name, uses) in _angularDartDependencies(package, packageDirs)) {
      plan.issues.add(MigrationIssue('${prefix}pubspec.yaml', null,
          'the dependency $name uses ${uses.join(', ')}: migrate it too (ngx migrate --from=ngdart) and '
          'depend on the migrated copy (a path dependency or dependency_overrides)'));
    }
  }

  if (plan.hasChanges) {
    final nested = [for (final p in packages.skip(1)) relative(p.path)];
    plan.notes.addAll([
      'dart pub get${nested.isEmpty ? '' : ' (also in ${nested.join(', ')})'}',
      'dart run ngx_next:ngx build   # generates the .ngx.dart and .template.dart files (no build_runner)'
          '${nested.isEmpty ? '' : '; run it in each package'}',
      'dart test -p chrome           # tests that use the page DOM (dart:html, package:web, ngx_test);'
          ' other tests also run in the VM with dart test',
    ]);
  }
  return plan;
}

/// The packages (directories with a pubspec.yaml) nested in [dir].
Iterable<Directory> _nestedPackages(Directory dir) sync* {
  for (final e in _sortedEntries(dir)) {
    if (e is! Directory || _skipped(e)) continue;
    if (File('${e.path}/pubspec.yaml').existsSync()) yield e;
    yield* _nestedPackages(e);
  }
}

/// Writes the changes of [plan] under [root].
void applyMigration(Directory root, MigrationPlan plan) {
  root = _normalized(root);
  for (final f in plan.files) {
    final file = File('${root.path}/${f.path}');
    final content = f.content;
    if (content == null) {
      if (file.existsSync()) file.deleteSync();
    } else {
      file.writeAsStringSync(content);
    }
  }
}

List<FileSystemEntity> _sortedEntries(Directory dir) =>
    dir.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));

bool _skipped(Directory dir) {
  final name = dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
  return _skippedDirectories.contains(name) || name.startsWith('.');
}

/// The Dart files of the package [dir], without those of the packages
/// nested in it.
Iterable<File> _dartFiles(Directory dir, {bool isRoot = false}) sync* {
  if (!isRoot && File('${dir.path}/pubspec.yaml').existsSync()) return;
  for (final e in _sortedEntries(dir)) {
    if (e is Directory) {
      if (!_skipped(e)) yield* _dartFiles(e);
    } else if (e is File && e.path.endsWith('.dart')) {
      yield e;
    }
  }
}

/// [dir] as an absolute path without `.` / `..` segments nor trailing
/// separator, so that the paths of its entries start with it.
Directory _normalized(Directory dir) {
  final path = dir.absolute.uri.normalizePath().toFilePath();
  final sep = Platform.pathSeparator;
  return Directory(path.length > 1 && path.endsWith(sep) ? path.substring(0, path.length - 1) : path);
}

/// What a removed build.yaml configured that the migration does not carry
/// over (the builders' options).
List<String> _buildYamlNotes(String content) {
  final notes = <String>[];
  final active = [
    for (final l in content.split(RegExp(r'\r?\n')))
      if (l.trim().isNotEmpty && !l.trimLeft().startsWith('#')) l,
  ];
  final text = active.join('\n');
  if (RegExp(r'^\s*sass_builder\b', multiLine: true).hasMatch(text)) {
    notes.add('sass_builder options are not carried over: ngx compiles the component stylesheets '
        '(configure Sass in ngx.json, see the README)');
  }
  if (RegExp(r'dart2js_args|compiler\s*:', multiLine: true).hasMatch(text)) {
    notes.add('build_web_compilers options are not carried over: pass the dart2js options to '
        'dart compile js (e.g. dart compile js -O2 -o build/main.dart.js web/main.dart)');
  }
  if (RegExp(r'^\s*sources\s*:', multiLine: true).hasMatch(text) ||
      RegExp(r'generate_for\s*:', multiLine: true).hasMatch(text)) {
    notes.add('the source globs (sources / generate_for) are not carried over: ngx build compiles the '
        'Dart files of lib/, web/, bin/, test/, example/ and benchmark/');
  }
  return notes;
}

/// The packages of the resolved dependency graph of [root]
/// (.dart_tool/package_config.json) that depend on an AngularDart package
/// and are not among the [migrated] package directories,
/// with those packages.
List<(String, List<String>)> _angularDartDependencies(Directory root, Set<String> migrated) {
  final config = File('${root.path}/.dart_tool/package_config.json');
  if (!config.existsSync()) return const [];
  final Object? json;
  try {
    json = jsonDecode(config.readAsStringSync());
  } on FormatException {
    return const [];
  }
  if (json is! Map<String, Object?>) return const [];
  final packages = json['packages'];
  if (packages is! List<Object?>) return const [];
  final ownName = _packageName(File('${root.path}/pubspec.yaml'));
  final result = <(String, List<String>)>[];
  for (final p in packages) {
    if (p is! Map<String, Object?>) continue;
    final name = p['name'];
    final rootUri = p['rootUri'];
    if (name is! String || rootUri is! String) continue;
    if (name == ownName || name == 'ngx_next' || removedDependencies.contains(name)) continue;
    final dir = config.parent.uri.resolve(rootUri.endsWith('/') ? rootUri : '$rootUri/');
    if (dir.scheme != 'file') continue;
    if (migrated.contains(_normalized(Directory.fromUri(dir)).path)) continue;
    final pubspec = File.fromUri(dir.resolve('pubspec.yaml'));
    if (!pubspec.existsSync()) continue;
    final uses = _dependencyNames(pubspec.readAsStringSync(), 'dependencies')
        .where(compatPackages.containsKey)
        .toList();
    if (uses.isNotEmpty) result.add((name, uses));
  }
  result.sort((a, b) => a.$1.compareTo(b.$1));
  return result;
}

String? _packageName(File pubspec) {
  if (!pubspec.existsSync()) return null;
  return RegExp(r'^name\s*:\s*([\w]+)', multiLine: true).firstMatch(pubspec.readAsStringSync())?.group(1);
}

/// The entry names of the top-level [section] of a pubspec.
List<String> _dependencyNames(String content, String section) {
  final names = <String>[];
  var inSection = false;
  int? entryIndent;
  for (final line in content.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final indent = line.length - trimmed.length;
    if (indent == 0) {
      inSection = RegExp('^$section\\s*:').hasMatch(line);
      entryIndent = null;
      continue;
    }
    if (!inSection) continue;
    entryIndent ??= indent;
    if (indent != entryIndent) continue;
    final m = RegExp(r'^([A-Za-z_]\w*)\s*:').firstMatch(trimmed);
    if (m != null) names.add(m.group(1)!);
  }
  return names;
}

/// The `ngx migrate` command.
Future<int> runMigrate(List<String> args) async {
  if (args.isNotEmpty && args.first == 'change-detection-eager') return _runChangeDetectionEager(args.sublist(1));
  String? from;
  var root = '.';
  var dryRun = false;
  String? path;
  String? git;
  String? ref;
  String? version;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    String value() {
      if (i + 1 >= args.length) throw FormatException('Missing value for $a.');
      return args[++i];
    }

    try {
      if (a.startsWith('--') && a.contains('=')) {
        // --name=value
        final eq = a.indexOf('=');
        final name = a.substring(0, eq);
        final v = a.substring(eq + 1);
        switch (name) {
          case '--from':
            from = v;
          case '--root':
            root = v;
          case '--path':
            path = v;
          case '--git':
            git = v;
          case '--ref':
            ref = v;
          case '--version':
            version = v;
          default:
            stderr.write('Unexpected argument "$a".\n\n$migrateUsage');
            return 64;
        }
        continue;
      }
      switch (a) {
        case '--from':
          from = value();
        case '--root':
          root = value();
        case '--dry-run':
          dryRun = true;
        case '--path':
          path = value();
        case '--git':
          git = value();
        case '--ref':
          ref = value();
        case '--version':
          version = value();
        case '-h':
        case '--help':
          stdout.write(migrateUsage);
          return 0;
        default:
          stderr.write('Unexpected argument "$a".\n\n$migrateUsage');
          return 64;
      }
    } on FormatException catch (e) {
      stderr.write('${e.message}\n\n$migrateUsage');
      return 64;
    }
  }
  if (from == null) {
    stderr.write('Missing --from.\n\n$migrateUsage');
    return 64;
  }
  if (from != 'ngdart') {
    stderr.writeln('ngx migrate: --from must be ngdart (the AngularDart packages and their ngx_* forks), got "$from".');
    return 64;
  }
  if ([path, git, version].where((v) => v != null).length > 1) {
    stderr.writeln('ngx migrate: use only one of --path, --git and --version.');
    return 64;
  }
  final String entry;
  if (git != null) {
    entry = ['  ngx_next:', '    git:', '      url: $git', if (ref != null) '      ref: $ref'].join('\n');
  } else if (version != null) {
    entry = '  ngx_next: $version';
  } else {
    path ??= await _runningPackageRoot();
    if (path == null) {
      stderr.writeln('ngx migrate: cannot locate the ngx_next package; pass --path, --git or --version.');
      return 64;
    }
    entry = "  ngx_next:\n    path: '${toPosixPath(absolutePath(path)).replaceAll("'", "''")}'";
  }
  final dir = Directory(root);
  if (!dir.existsSync()) {
    stderr.writeln('ngx migrate: ${dir.path} does not exist.');
    return 64;
  }
  final plan = planMigration(dir, ngxNextEntry: entry);
  if (!dryRun) applyMigration(dir, plan);
  stdout.write(plan.summary(dryRun: dryRun));
  return 0;
}

/// Root of the ngx_next package that runs this code (null in an AOT
/// executable, where package URIs cannot be resolved).
Future<String?> _runningPackageRoot() async {
  final lib = await Isolate.resolvePackageUri(Uri.parse('package:ngx_next/core.dart'));
  if (lib == null || lib.scheme != 'file') return null;
  return File.fromUri(lib).parent.parent.path;
}

// ---------------------------------------------------------------------------
// ngx migrate change-detection-eager
// ---------------------------------------------------------------------------

/// The usage of `ngx migrate change-detection-eager`.
const String changeDetectionEagerUsage = '''
Usage: ngx migrate change-detection-eager [options]

Keeps the change detection of the components of a package as it was before
OnPush became the default (Angular 22's change-detection-eager migration):
adds `changeDetection: ChangeDetectionStrategy.eager` to every ngx_next
@Component without a `changeDetection`, and imports ChangeDetectionStrategy
where the import of package:ngx_next/core.dart has a `show` list. Components
of the AngularDart dialect are left alone: they are checked always, as in
ngdart. Running it again changes nothing.

Options:
  --root <dir>   Package root (default: current directory).
  --dry-run      Print the changes without writing them.
''';

/// The libraries of ngx_next that export both `Component` and
/// `ChangeDetectionStrategy`.
const Set<String> _componentLibraries = {'package:ngx_next/core.dart'};

/// Plans Angular 22's change-detection-eager migration
/// (packages/core/schematics/migrations/change-detection-eager) for the Dart
/// files of the package at [root].
MigrationPlan planChangeDetectionEager(Directory root) {
  final plan = MigrationPlan();
  root = _normalized(root);
  final rootPath = root.path;
  String relative(String path) => toPosixPath(path.substring(rootPath.length + 1));
  final packageName = _packageName(File('$rootPath/pubspec.yaml'));

  final sources = <String, String>{};
  final infos = <String, DartLibraryInfo>{};
  for (final file in _dartFiles(root, isRoot: true)) {
    final path = relative(file.path);
    if (path.endsWith('.ngx.dart') || path.endsWith('.template.dart')) continue;
    final source = file.readAsStringSync();
    try {
      infos[path] = scanDartLibrary(source, uri: path);
      sources[path] = source;
    } on Object catch (e) {
      plan.issues.add(MigrationIssue(path, null, 'not scanned: $e'));
    }
  }

  // The library a part belongs to: its imports are those of the library.
  String? ownerOf(String path) {
    final partOf = infos[path]!.partOf;
    if (partOf == null) return path;
    if (partOf.isNameReference) {
      for (final e in infos.entries) {
        if (e.value.partOf == null && e.value.libraryName == partOf.uri) return e.key;
      }
      return null;
    }
    final uri = Uri.parse(partOf.uri);
    if (uri.scheme == 'package') {
      final segments = uri.pathSegments;
      if (segments.isEmpty || segments.first != packageName) return null;
      return ['lib', ...segments.skip(1)].join('/');
    }
    return Uri.parse(path).resolveUri(uri).path;
  }

  final edits = <String, Map<int, (int, String)>>{};
  final changes = <String, List<String>>{};
  void edit(String path, int start, int end, String text) => (edits[path] ??= {})[start] = (end, text);

  for (final path in infos.keys.toList()..sort()) {
    var info = infos[path]!;
    if (!info.classes.any((c) => c.annotations.any((a) => a.name == 'Component'))) continue;
    final owner = ownerOf(path);
    final ownerInfo = owner == null ? null : infos[owner];
    if (owner == null || ownerInfo == null) {
      plan.issues.add(MigrationIssue(path, null, 'the library of this part was not found: migrate it by hand'));
      continue;
    }
    if (owner != path) {
      // The prefixes of a part are those of its library.
      info = scanDartLibrary(sources[path]!, uri: path, importPrefixes: {
        for (final d in ownerInfo.imports)
          if (d.prefix != null) d.prefix!,
      });
    }
    final source = sources[path]!;
    final declaresStrategy = [owner, path].any((p) => infos[p]!.classes.any((c) => c.name == 'ChangeDetectionStrategy'));
    for (final c in info.classes) {
      for (final a in c.annotations) {
        if (a.name != 'Component' || a.constructorName != null) continue;
        final import = _componentImport(ownerInfo, a.prefix);
        final args = a.arguments;
        if (import == null || args == null || args.named.containsKey('changeDetection')) continue;
        final line = _lineOf(source, a.offset);
        if (import.hide.contains('ChangeDetectionStrategy') || (import.prefix == null && declaresStrategy)) {
          plan.issues.add(MigrationIssue(path, line,
              'ChangeDetectionStrategy of package:ngx_next/core.dart is not visible here: add '
              '`changeDetection: ChangeDetectionStrategy.eager` to ${c.name} by hand'));
          continue;
        }
        final strategy = '${import.prefix == null ? '' : '${import.prefix}.'}ChangeDetectionStrategy.eager';
        if (import.show.isNotEmpty && !import.show.contains('ChangeDetectionStrategy')) {
          final (at, added) = _showInsertion(sources[owner]!, import);
          edit(owner, at, at, added);
          (changes[owner] ??= []).add('import ChangeDetectionStrategy from package:ngx_next/core.dart');
        }
        final (start, end, text) = _changeDetectionInsertion(source, args, strategy);
        edit(path, start, end, text);
        (changes[path] ??= []).add('${c.name}: changeDetection: $strategy (line $line)');
      }
    }
  }

  for (final path in edits.keys.toList()..sort()) {
    final source = sources[path]!;
    final b = StringBuffer();
    var last = 0;
    for (final start in edits[path]!.keys.toList()..sort()) {
      final (end, text) = edits[path]![start]!;
      b
        ..write(source.substring(last, start))
        ..write(text);
      last = end;
    }
    b.write(source.substring(last));
    plan.files.add(FileChange(path, b.toString(), [...{...?changes[path]}]));
  }
  if (plan.hasChanges) {
    plan.notes.add('dart run ngx_next:ngx build   # regenerates the .ngx.dart files');
  }
  return plan;
}

/// The import of [library] that gives it `Component` of ngx_next, as
/// `@prefix.Component` (or `@Component` for a null [prefix]) names it.
DartDirective? _componentImport(DartLibraryInfo library, String? prefix) {
  for (final d in library.imports) {
    if (d.prefix != prefix || !_componentLibraries.contains(d.uri)) continue;
    if (d.hide.contains('Component') || (d.show.isNotEmpty && !d.show.contains('Component'))) continue;
    return d;
  }
  return null;
}

/// Where `, ChangeDetectionStrategy` goes in the `show` list of [import].
(int, String) _showInsertion(String source, DartDirective import) {
  final text = source.substring(import.offset, import.end);
  final show = RegExp(r'\bshow\b').firstMatch(text)!;
  final hide = RegExp(r'\bhide\b').firstMatch(text.substring(show.end));
  final listEnd = show.end + (hide?.start ?? text.length - show.end);
  final last = import.show.last;
  final name = RegExp('\\b${RegExp.escape(last)}\\b').allMatches(text.substring(0, listEnd)).last;
  return (import.offset + name.end, ', ChangeDetectionStrategy');
}

/// The insertion of `changeDetection: [strategy]` in the arguments [args] of
/// a component: before its last named argument, as Angular inserts it before
/// the last property, on a line of its own when that argument starts one.
(int, int, String) _changeDetectionInsertion(String source, DartArguments args, String strategy) {
  final property = 'changeDetection: $strategy';
  if (args.named.isEmpty) {
    if (args.positional.isEmpty) return (args.offset + 1, args.offset + 1, property);
    final last = args.positional.map((e) => e.end).reduce((a, b) => a > b ? a : b);
    return (last, last, ', $property');
  }
  final last = args.named.entries.reduce((a, b) => a.value.offset > b.value.offset ? a : b);
  final at = source.lastIndexOf(RegExp('\\b${RegExp.escape(last.key)}\\s*:'), last.value.offset);
  final lineStart = source.lastIndexOf('\n', at - 1) + 1;
  final before = source.substring(lineStart, at);
  if (before.trim().isEmpty) return (at, at, '$property,\n$before');
  return (at, at, '$property, ');
}

Future<int> _runChangeDetectionEager(List<String> args) async {
  var root = '.';
  var dryRun = false;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '-h' || a == '--help') {
      stdout.write(changeDetectionEagerUsage);
      return 0;
    } else if (a == '--dry-run') {
      dryRun = true;
    } else if (a == '--root' && i + 1 < args.length) {
      root = args[++i];
    } else if (a.startsWith('--root=')) {
      root = a.substring('--root='.length);
    } else {
      stderr.write('Unexpected argument "$a".\n\n$changeDetectionEagerUsage');
      return 64;
    }
  }
  final dir = Directory(root);
  if (!dir.existsSync()) {
    stderr.writeln('ngx migrate: ${dir.path} does not exist.');
    return 64;
  }
  final plan = planChangeDetectionEager(dir);
  if (!dryRun) applyMigration(dir, plan);
  stdout.write(plan.summary(dryRun: dryRun));
  return 0;
}
