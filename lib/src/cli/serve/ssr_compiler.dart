// Incremental compiler of the app's server program for `ngx serve`: the Dart
// SDK's resident frontend_server with `--target vm`.
//
// A Dart VM given a source file compiles the whole program before it runs it,
// and keeps the compiler in memory. Here only the libraries a change affects
// are compiled, and the new VM loads the kernel file of the program. The
// process is a new one each time, so no state of the previous code (a `final`
// list of routes, a cache) is left, as it would be after a hot reload.
import 'dart:io';

import '../paths.dart';
import 'frontend_server.dart';
import 'web_compiler.dart' show DartSdk, PackageConfig, defineArguments;

class SsrCompileResult {
  /// The VM is to run [program].
  const SsrCompileResult(this.program, {this.output = ''}) : success = true;

  /// The program has the compile errors in [output].
  const SsrCompileResult.failed(this.output)
      : program = null,
        success = false;

  final bool success;

  /// The kernel file of the program, or null when it has to run from source
  /// (see [SsrCompiler]).
  final String? program;

  /// Compiler messages (CFE format).
  final String output;
}

/// Compiles the server program [entry] to a kernel file.
///
/// `Platform.script` is the kernel file in a program that runs from one, and
/// programs use it to find files next to their source. One that mentions it
/// in any of its libraries runs from source, and is not compiled here.
class SsrCompiler {
  SsrCompiler({
    required String entry,
    required String root,
    required String outDir,
    required this.sdk,
    required this.packagesFile,
    String? source,
    this.environment = const {},
  })  : entry = normalizePath(entry),
        source = normalizePath(source ?? entry),
        root = normalizePath(root),
        outDir = normalizePath(outDir);

  /// Absolute path of the server entrypoint.
  final String entry;

  /// Absolute package root.
  final String root;

  /// Scratch directory (`.dart_tool/ngx/serve`).
  final String outDir;
  final DartSdk sdk;
  final String packagesFile;

  /// The library to compile, when it is not [entry] itself. A program that
  /// runs from source runs [entry].
  final String source;

  /// The constants of `String.fromEnvironment`.
  final Map<String, String> environment;

  FrontendServerClient? _fs;
  late PackageConfig _packages;
  (DateTime, int)? _packagesStamp;

  /// Whether [_fs] holds a compilation without errors.
  bool _accepted = false;

  /// The files that changed since the last compilation without errors.
  final Set<String> _changed = {};

  /// The files of the program, with whether they mention `Platform.script`.
  final Map<String, bool> _sources = {};
  Future<void> _last = Future<void>.value();
  bool _closed = false;

  String get _entryUri => Uri.file(source).toString();

  /// Records that [files] (absolute paths) changed.
  void invalidate(Iterable<String> files) {
    for (final f in files) {
      if (f.endsWith('.dart')) _changed.add(normalizePath(f));
    }
  }

  /// Compiles the current code. Calls run one after the other.
  Future<SsrCompileResult> compile() {
    final result = _last.then((_) => _compile());
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<SsrCompileResult> _compile() async {
    if (_closed) return const SsrCompileResult(null);
    final stat = File(packagesFile).statSync();
    final stamp = (stat.modified, stat.size);
    if (stamp != _packagesStamp) {
      // The dependencies changed: the compiler reads them when it starts.
      await _discard();
      _packagesStamp = stamp;
      _packages = PackageConfig.load(File(packagesFile));
    }
    final sent = Set<String>.of(_changed);
    for (final f in sent) {
      if (_sources.containsKey(f)) _sources[f] = _mentionsScript(f);
    }
    if (_sources.containsValue(true)) {
      // The compiler has nothing to do until that changes.
      await _quit();
      return const SsrCompileResult(null);
    }

    final FrontendServerResult r;
    var fs = _fs;
    if (fs == null) {
      _sources.clear();
      fs = _fs = await _start();
      r = await fs.compile(_entryUri);
    } else {
      r = await fs.recompileFull(_entryUri, [for (final f in sent) ..._urisFor(f)]);
    }
    for (final uri in r.removed) {
      _sources.remove(_pathOf(uri));
    }
    for (final uri in r.added) {
      final path = _pathOf(uri);
      if (path != null) _sources[path] = _mentionsScript(path);
    }

    if (r.crashed) {
      await _discard();
      if (_closed) return const SsrCompileResult(null);
      final code = r.exitCode;
      final trace = (r.exited ? r.stderr : fs.stderrTail).trim().split('\n').take(16).join('\n');
      // The VM has its own compiler.
      return SsrCompileResult(null,
          output: 'The compiler of the SSR server (frontend_server) crashed${code == null ? '' : ' (exit code $code)'}; '
              'running the server from source.\n$trace');
    }
    if (r.errorCount > 0) {
      if (_accepted) {
        await fs.reject();
      } else {
        // There is no state to go back to.
        await _discard();
      }
      return SsrCompileResult.failed(r.output);
    }
    await fs.accept();
    _accepted = true;
    _changed.removeAll(sent);
    if (_sources.containsValue(true)) {
      await _quit();
      return const SsrCompileResult(null);
    }
    return SsrCompileResult(r.outputFile, output: r.output);
  }

  Future<FrontendServerClient> _start() {
    final dir = Directory(joinPath(outDir, 'ssr'))..createSync(recursive: true);
    return FrontendServerClient.start(
      aotRuntime: sdk.aotRuntime,
      snapshot: sdk.snapshot('frontend_server_aot.dart.snapshot'),
      workingDirectory: root,
      args: [
        '--sdk-root=${sdk.internal}${Platform.pathSeparator}',
        // A URI, as in ddc_compiler.dart.
        '--platform=${Uri.file(joinPath(sdk.internal, 'vm_platform_strong.dill'))}',
        '--target=vm',
        '--packages=$packagesFile',
        '--output-dill=${joinPath(dir.path, 'server.dill')}',
        '--incremental',
        '--enable-asserts',
        ...defineArguments(environment),
      ],
    );
  }

  List<String> _urisFor(String path) => [
        Uri.file(path).toString(),
        if (_packages.packageUriFor(path) case final uri?) '$uri',
      ];

  static String? _pathOf(String uri) {
    final u = Uri.tryParse(uri);
    return u != null && u.isScheme('file') ? normalizePath(u.toFilePath()) : null;
  }

  static final RegExp _script = RegExp(r'\bPlatform\s*\.\s*script\b');

  static bool _mentionsScript(String path) {
    try {
      return File(path).readAsStringSync().contains(_script);
    } on FileSystemException {
      // Deleted, or not UTF-8: the compiler reports it.
      return false;
    }
  }

  /// Stops the compiler; the next compilation starts from scratch.
  Future<void> _quit() async {
    final fs = _fs;
    _fs = null;
    _accepted = false;
    await fs?.quit();
  }

  /// [_quit], forgetting the files of the program too.
  Future<void> _discard() async {
    _sources.clear();
    await _quit();
  }

  Future<void> close() async {
    _closed = true;
    await _quit();
    // A compiler that was starting.
    await _last;
    await _quit();
  }
}
