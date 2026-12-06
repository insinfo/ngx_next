// Runs the sass-spec suite (https://github.com/sass/sass-spec) against the
// Dart Sass port in lib/src/third_party/sass, with the same semantics as
// sass-spec's own runner uses for `--impl dart-sass`:
//
// * every directory containing `input.scss` / `input.sass` is a test case;
//   `.hrx` archives are extracted next to themselves while their tests run
//   (and removed afterwards), like sass-spec's `VirtualDirectory`;
// * `options.yml` files are merged from the root down; `:ignore_for` and
//   `:todo` entries mentioning `dart-sass` skip the test, `:warning_todo`
//   skips the warning comparison;
// * the test is compiled like `sass --verbose --no-unicode --no-color
//   --load-path=<spec dir> input.scss` run from the test directory: stdout
//   is the CSS plus a newline, stderr gets warnings and the error message;
// * expected `output-dart-sass.css` / `error-dart-sass` / `warning-dart-sass`
//   override `output.css` / `error` / `warning`; outputs, warnings and errors
//   are compared in full after sass-spec's `normalizeOutput`.
//
// Usage:
//   dart run tool/sass_spec.dart <sass-spec checkout> [options] [spec paths]
//
// Options:
//   --async             Use the asynchronous compiler API.
//   --run-todo          Also run tests marked `:todo` for dart-sass.
//   --failures=<file>   Write every failure (with diffs) to <file>.
//   -v                  Print each failing test's name.
//
// Spec paths (relative to the checkout's `spec/` directory, e.g.
// `core_functions/color`) restrict the run to those directories/archives.
//
// This is not part of `dart test` because it needs the external checkout.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/sass/sass.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:ngx_next/src/third_party/term_glyph/term_glyph.dart'
    as term_glyph;

const _impl = 'dart-sass';

Future<void> main(List<String> args) async {
  var positional = <String>[];
  var useAsync = false;
  var runTodo = false;
  var verbose = false;
  String? failuresPath;
  for (var arg in args) {
    if (arg == '--async') {
      useAsync = true;
    } else if (arg == '--run-todo') {
      runTodo = true;
    } else if (arg == '-v') {
      verbose = true;
    } else if (arg.startsWith('--failures=')) {
      failuresPath = arg.substring('--failures='.length);
    } else if (arg.startsWith('-')) {
      stderr.writeln('Unknown option $arg');
      exit(64);
    } else {
      positional.add(arg);
    }
  }
  if (positional.isEmpty) {
    stderr.writeln('Usage: dart run tool/sass_spec.dart <sass-spec checkout> '
        '[--async] [--run-todo] [--failures=<file>] [-v] [spec paths...]');
    exit(64);
  }
  var specRoot = p.normalize(p.absolute(positional.first, 'spec'));
  if (!Directory(specRoot).existsSync()) {
    stderr.writeln('$specRoot does not exist.');
    exit(66);
  }
  var only = positional.skip(1).map((path) => p.normalize(path)).toList();

  // --no-unicode
  term_glyph.ascii = true;

  var runner = _Runner(specRoot, useAsync: useAsync, runTodo: runTodo);
  var watch = Stopwatch()..start();
  await runner.runDirectory(_RealDir(specRoot, null), only);
  watch.stop();

  var counts = runner.counts;
  print('');
  print('sass-spec (${useAsync ? 'async' : 'sync'} API): '
      '${counts['pass']} passed, ${counts['fail']} failed, '
      '${counts['todo']} todo, ${counts['skip']} skipped '
      '(${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s)');
  if (verbose || runner.failures.length <= 50) {
    for (var failure in runner.failures) {
      print('  FAIL ${failure.path}: ${failure.message}');
    }
  }
  if (failuresPath != null) {
    var buffer = StringBuffer();
    for (var failure in runner.failures) {
      buffer
        ..writeln('=' * 78)
        ..writeln('${failure.path}: ${failure.message}')
        ..writeln(failure.detail);
    }
    File(failuresPath).writeAsStringSync(buffer.toString());
  }
  exitCode = runner.failures.isEmpty ? 0 : 1;
}

class _Failure {
  final String path;
  final String message;
  final String detail;
  _Failure(this.path, this.message, this.detail);
}

class _Runner {
  final String specRoot;
  final bool useAsync;
  final bool runTodo;
  final counts = {'pass': 0, 'fail': 0, 'todo': 0, 'skip': 0};
  final failures = <_Failure>[];

  _Runner(this.specRoot, {required this.useAsync, required this.runTodo});

  String _rel(String path) => p.relative(path, from: specRoot);

  /// Mirrors sass-spec's `SpecDirectory.forEachTest`, with [only] restricting
  /// the run to some subpaths.
  Future<void> runDirectory(_SpecDir dir, List<String> only) async {
    var rel = dir.path == specRoot ? '.' : _rel(dir.path);
    var selected = only.isEmpty ||
        only.any((path) => path == rel || p.isWithin(path, rel));
    var hasSelectedChild =
        only.any((path) => rel == '.' || p.isWithin(rel, path));
    if (!selected && !hasSelectedChild) return;

    if (dir is _VirtualDir && dir.isArchiveRoot) dir.writeToDisk();
    try {
      if (selected && dir.isTestDir) {
        await _runTest(dir);
      } else {
        for (var subdir in dir.subdirs()) {
          await runDirectory(subdir, selected ? const [] : only);
        }
      }
    } finally {
      if (dir is _VirtualDir && dir.isArchiveRoot) dir.deleteFromDisk();
    }
  }

  Future<void> _runTest(_SpecDir dir) async {
    var options = dir.options();
    if (options.has(':ignore_for')) {
      counts['skip'] = counts['skip']! + 1;
      return;
    }
    if (options.has(':todo') && !runTodo) {
      counts['todo'] = counts['todo']! + 1;
      return;
    }
    var skipWarning = options.has(':warning_todo') && !runTodo;

    _Result? expected;
    String? failure;
    String detail = '';
    try {
      expected = _expectedResult(dir);
    } on _SpecError catch (error) {
      failure = error.message;
    }
    if (expected != null) {
      var actual = await _compile(dir);
      (failure, detail) = _compare(expected, actual, skipWarning: skipWarning);
    } else {
      failure ??= 'Test case is missing an output file';
    }

    if (failure == null) {
      counts['pass'] = counts['pass']! + 1;
    } else {
      counts['fail'] = counts['fail']! + 1;
      failures.add(_Failure(_rel(dir.path), failure, detail));
    }
  }

  _Result? _expectedResult(_SpecDir dir) {
    if (dir.hasFile('output-$_impl.css') && dir.hasFile('error-$_impl')) {
      throw _SpecError('Found both output and error file for $_impl.');
    }
    if (dir.hasFile('output.css') && dir.hasFile('error')) {
      throw _SpecError('Found both `output.css` and `error` file.');
    }
    bool isSuccess;
    if (dir.hasFile('output-$_impl.css')) {
      isSuccess = true;
    } else if (dir.hasFile('error-$_impl')) {
      isSuccess = false;
    } else if (dir.hasFile('output.css')) {
      isSuccess = true;
    } else if (dir.hasFile('error')) {
      isSuccess = false;
    } else {
      return null;
    }
    String resultFile(String type) {
      var ext = type == 'output' ? '.css' : '';
      var override = '$type-$_impl$ext';
      return dir.hasFile(override) ? override : '$type$ext';
    }

    var expected = dir.readFile(resultFile(isSuccess ? 'output' : 'error'));
    var warningFile = resultFile('warning');
    var warning = dir.hasFile(warningFile) ? dir.readFile(warningFile) : null;
    return isSuccess
        ? _Result.success(expected, warning)
        : _Result.error(expected);
  }

  /// Compiles the test in [dir] the way the `sass` executable does.
  Future<_Result> _compile(_SpecDir dir) async {
    var input = dir.hasFile('input.sass') ? 'input.sass' : 'input.scss';
    var stdoutBuffer = StringBuffer();
    var stderrBuffer = StringBuffer();
    var status = 0;
    var previousCwd = Directory.current;
    Directory.current = dir.path;
    try {
      await IOOverrides.runZoned(
        () async {
          try {
            var result = useAsync
                ? await compileToResultAsync(
                    input,
                    importers: [FilesystemImporter.noLoadPath],
                    loadPaths: [specRoot],
                    logger: Logger.stderr(),
                    verbose: true,
                  )
                : compileToResult(
                    input,
                    importers: [FilesystemImporter.noLoadPath],
                    loadPaths: [specRoot],
                    logger: Logger.stderr(),
                    verbose: true,
                  );
            if (result.css.isNotEmpty) stdoutBuffer.writeln(result.css);
          } on SassException catch (error) {
            stderrBuffer.writeln(error.toString(color: false));
            status = 65;
          } on FileSystemException catch (error) {
            var path = error.path;
            stderrBuffer.writeln(path == null
                ? error.message
                : 'Error reading ${p.relative(path)}: ${error.message}.');
            status = 66;
          } catch (error, stackTrace) {
            stderrBuffer
              ..writeln('Unexpected exception:')
              ..writeln(error)
              ..writeln()
              ..writeln()
              ..writeln(stackTrace);
            status = 255;
          }
        },
        stdout: () => _CapturingStdout(stdoutBuffer),
        stderr: () => _CapturingStdout(stderrBuffer),
      );
    } finally {
      Directory.current = previousCwd;
    }
    var normalizedStderr =
        stderrBuffer.toString().replaceAll(RegExp(r'(\r?\n)+$'), '\n');
    return status == 0
        ? _Result.success(stdoutBuffer.toString(), normalizedStderr)
        : _Result.error(normalizedStderr);
  }

  (String?, String) _compare(
    _Result expected,
    _Result actual, {
    required bool skipWarning,
  }) {
    if (expected.isSuccess) {
      if (!actual.isSuccess) {
        return ('Test case should succeed but it did not', actual.error!);
      }
      var diff = _diff(expected.output!, actual.output!);
      if (diff != null) return ('Expected did not match output', diff);
      var expectedWarning = expected.warning ?? '';
      var actualWarning = actual.warning ?? '';
      if ((expectedWarning.isNotEmpty || actualWarning.isNotEmpty) &&
          !skipWarning) {
        var diff = _diff(expectedWarning, actualWarning);
        if (diff != null) return ('Expected did not match warning', diff);
      }
    } else {
      if (actual.isSuccess) {
        return ('Expected test to fail but it did not', actual.output!);
      }
      var diff = _diff(expected.error!, actual.error!);
      if (diff != null) return ('Expected did not match error', diff);
    }
    return (null, '');
  }

  /// sass-spec's `normalizeOutput`.
  static String _normalize(String output) => output
      .replaceAll(RegExp(r'(\r?\n)+'), '\n')
      .replaceAllMapped(
          RegExp(r'[-_/a-zA-Z0-9]+(input\.s[ca]ss)'), (match) => match[1]!);

  static String? _diff(String expected, String actual) {
    expected = _normalize(expected);
    actual = _normalize(actual);
    if (expected == actual) return null;
    return '--- expected\n$expected\n+++ actual\n$actual';
  }
}

class _SpecError implements Exception {
  final String message;
  _SpecError(this.message);
}

class _Result {
  final bool isSuccess;
  final String? output;
  final String? warning;
  final String? error;

  _Result.success(this.output, this.warning)
      : isSuccess = true,
        error = null;
  _Result.error(this.error)
      : isSuccess = false,
        output = null,
        warning = null;
}

/// The merged `options.yml` data of a spec directory.
class _Options {
  final Map<String, List<String>> lists;
  _Options(this.lists);

  static _Options parse(String yaml) {
    var lists = <String, List<String>>{};
    String? key;
    for (var line in const LineSplitter().convert(yaml)) {
      var trimmed = line.trim();
      if (trimmed.isEmpty || trimmed == '---' || trimmed.startsWith('#')) {
        continue;
      }
      if (trimmed.startsWith('- ')) {
        if (key != null) lists[key]!.add(_unquote(trimmed.substring(2)));
        continue;
      }
      var colon = trimmed.indexOf(':', 1);
      if (colon == -1) continue;
      key = trimmed.substring(0, colon);
      var value = trimmed.substring(colon + 1).trim();
      lists[key] = [];
      if (value.startsWith('[') && value.endsWith(']')) {
        lists[key]!.addAll(value
            .substring(1, value.length - 1)
            .split(',')
            .map((item) => _unquote(item.trim()))
            .where((item) => item.isNotEmpty));
      } else if (value.isNotEmpty) {
        lists[key]!.add(_unquote(value));
      }
    }
    return _Options(lists);
  }

  static String _unquote(String value) {
    if (value.length >= 2 &&
        (value.startsWith('"') && value.endsWith('"') ||
            value.startsWith("'") && value.endsWith("'"))) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  _Options merge(_Options other) {
    var merged = <String, List<String>>{};
    for (var key in {...lists.keys, ...other.lists.keys}) {
      merged[key] = [...?lists[key], ...?other.lists[key]];
    }
    return _Options(merged);
  }

  /// Like sass-spec's `hasForImpl`: any entry that contains the impl name.
  bool has(String key) =>
      lists[key]?.any((item) => item.contains(_impl)) ?? false;
}

/// A spec directory, either on disk or inside an HRX archive.
abstract class _SpecDir {
  final String path;
  final _SpecDir? parent;
  _Options? _options;

  _SpecDir(this.path, this.parent);

  bool hasFile(String name);
  String readFile(String name);
  List<_SpecDir> subdirs();

  bool get isTestDir => hasFile('input.scss') || hasFile('input.sass');

  _Options options() {
    if (_options case var options?) return options;
    var direct = hasFile('options.yml')
        ? _Options.parse(readFile('options.yml'))
        : _Options({});
    return _options = parent?.options().merge(direct) ?? direct;
  }
}

class _RealDir extends _SpecDir {
  _RealDir(super.path, super.parent);

  @override
  bool hasFile(String name) => File(p.join(path, name)).existsSync();

  @override
  String readFile(String name) =>
      utf8.decode(File(p.join(path, name)).readAsBytesSync(),
          allowMalformed: true);

  @override
  List<_SpecDir> subdirs() {
    var entries = Directory(path).listSync()
      ..sort((a, b) => a.path.compareTo(b.path));
    var result = <_SpecDir>[];
    var dirNames = <String>{};
    for (var entry in entries) {
      if (entry is Directory) dirNames.add(p.basename(entry.path));
    }
    for (var entry in entries) {
      if (entry is Directory) {
        result.add(_RealDir(entry.path, this));
      } else if (entry is File && entry.path.endsWith('.hrx')) {
        var name = p.basenameWithoutExtension(entry.path);
        if (dirNames.contains(name)) {
          // A stale extraction from an interrupted run.
          Directory(p.join(path, name)).deleteSync(recursive: true);
          result.removeWhere((dir) => p.basename(dir.path) == name);
        }
        result.add(_VirtualDir.fromArchive(entry.path, this));
      }
    }
    return result;
  }
}

class _VirtualDir extends _SpecDir {
  final Map<String, String> files;
  final Map<String, _VirtualDir> _subdirs;
  final bool isArchiveRoot;

  _VirtualDir(super.path, super.parent, this.files, this._subdirs,
      {required this.isArchiveRoot});

  factory _VirtualDir.fromArchive(String hrxPath, _SpecDir parent) {
    var root = p.join(p.dirname(hrxPath), p.basenameWithoutExtension(hrxPath));
    var entries = _parseHrx(File(hrxPath).readAsStringSync(), hrxPath);
    return _VirtualDir._build(root, parent, '', entries, isArchiveRoot: true);
  }

  static _VirtualDir _build(String path, _SpecDir? parent, String prefix,
      Map<String, String?> entries,
      {required bool isArchiveRoot}) {
    var files = <String, String>{};
    var subdirNames = <String>[];
    for (var MapEntry(key: name, value: contents) in entries.entries) {
      if (!name.startsWith(prefix)) continue;
      var rest = name.substring(prefix.length);
      var slash = rest.indexOf('/');
      if (slash == -1) {
        if (contents != null) files[rest] = contents;
      } else {
        var dirName = rest.substring(0, slash);
        if (!subdirNames.contains(dirName)) subdirNames.add(dirName);
      }
    }
    var subdirs = <String, _VirtualDir>{};
    var dir = _VirtualDir(path, parent, files, subdirs,
        isArchiveRoot: isArchiveRoot);
    for (var name in subdirNames) {
      subdirs[name] = _build(p.join(path, name), dir, '$prefix$name/', entries,
          isArchiveRoot: false);
    }
    return dir;
  }

  @override
  bool hasFile(String name) => files.containsKey(name);

  @override
  String readFile(String name) => files[name]!;

  @override
  List<_SpecDir> subdirs() => _subdirs.values.toList();

  void writeToDisk() {
    Directory(path).createSync(recursive: true);
    for (var MapEntry(key: name, value: contents) in files.entries) {
      File(p.join(path, name)).writeAsStringSync(contents);
    }
    for (var subdir in _subdirs.values) {
      subdir.writeToDisk();
    }
  }

  void deleteFromDisk() {
    var dir = Directory(path);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// Parses an HRX archive (https://github.com/google/hrx) into a map from paths
/// to file contents (`null` for explicit directories), in archive order.
Map<String, String?> _parseHrx(String text, String hrxPath) {
  var boundaryMatch = RegExp(r'^<=+>').firstMatch(text);
  if (boundaryMatch == null) {
    throw FormatException('Invalid HRX archive $hrxPath');
  }
  var boundary = boundaryMatch[0]!;
  var entries = <String, String?>{};
  // Each chunk starts right after a boundary.
  var chunks = text.substring(boundary.length).split('\n$boundary');
  for (var chunk in chunks) {
    if (!chunk.startsWith(' ')) continue; // A comment.
    var newline = chunk.indexOf('\n');
    var path = newline == -1 ? chunk.substring(1) : chunk.substring(1, newline);
    if (path.endsWith('/')) {
      entries[path.substring(0, path.length - 1)] = null;
      continue;
    }
    // The newline before the next boundary was consumed by the split. Like
    // node-hrx, the last file of the archive keeps its trailing newline.
    entries[path] = newline == -1 ? '' : chunk.substring(newline + 1);
  }
  return entries;
}

/// A [Stdout] that appends everything written to it to a [StringBuffer].
class _CapturingStdout implements Stdout {
  final StringBuffer _buffer;
  _CapturingStdout(this._buffer);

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
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('_CapturingStdout.${invocation.memberName}');
}
