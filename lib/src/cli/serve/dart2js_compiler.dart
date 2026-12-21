// dart2js and dart2wasm development compilation.
//
// dart2js is whole-program, so every rebuild recompiles everything. To cut
// startup and JIT warm-up out of each rebuild, the compiler runs in a
// persistent process in dart2js' `--batch` mode (one argument line per
// compilation on stdin, `>>> TEST OK|FAIL|CRASH` on stdout and
// `>>> EOF STDERR` on stderr). The snapshot is invoked the way
// `dart compile js` does it (`--invoker=dart_cli`).
//
// dart2wasm has no batch mode; each rebuild runs `dart compile wasm`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../paths.dart';
import 'diagnostics.dart';
import 'mime.dart';
import 'processes.dart';
import 'source_map_contents.dart';
import 'web_compiler.dart';

// TODO(serve): dart2wasm has no batch/resident mode in Dart 3.6; each rebuild
// starts `dart compile wasm` (about 0.9 s on a tiny app).

class Dart2JsCompiler implements WebCompiler {
  Dart2JsCompiler({
    required String root,
    required String entry,
    required String webDir,
    required String outDir,
    required this.sdk,
    required this.packagesFile,
    String? source,
    this.environment = const {},
    this.optimizationLevel = 1,
    this.batch = true,
  })  : root = normalizePath(root),
        entry = normalizePath(entry),
        source = normalizePath(source ?? entry),
        webDir = normalizePath(webDir),
        outDir = normalizePath(outDir);

  final String root;
  final String entry;
  final String webDir;
  final String outDir;
  final DartSdk sdk;
  final String packagesFile;

  /// The library to compile, when it is not [entry] itself (which names the
  /// script of the page).
  final String source;

  /// The constants of `String.fromEnvironment`.
  final Map<String, String> environment;
  final int optimizationLevel;

  /// Keep one warm dart2js process (`--batch`) instead of one per rebuild.
  final bool batch;

  Process? _process;
  _BatchReader? _reader;

  @override
  String get name => 'dart2js';

  String get _entryWebRel => _relTo(entry, webDir);

  @override
  String get entryUrlPath => '/$_entryWebRel.js';

  String get _outRoot => joinPath(outDir, 'dart2js');
  String get outputFile => normalizePath('$_outRoot/$_entryWebRel.js');

  List<String> get _args => [
        '--invoker=dart_cli',
        '--libraries-spec=${sdk.librariesSpec}',
        '--packages=$packagesFile',
        '-O$optimizationLevel',
        '--enable-asserts',
        ...defineArguments(environment),
        '-o',
        outputFile,
        source,
      ];

  @override
  Future<WebCompileResult> start() => _compile();

  @override
  Future<WebCompileResult> recompile(Set<String> changedFiles) => _compile();

  Future<WebCompileResult> _compile() async {
    final sw = Stopwatch()..start();
    File(outputFile).parent.createSync(recursive: true);
    final ProcessOutput out;
    if (batch) {
      out = await _compileInBatch();
    } else {
      final cmd = sdk.dart2jsCommand;
      final r = await runTool(cmd.first, [...cmd.skip(1), ..._args], workingDirectory: root);
      out = ProcessOutput(r.exitCode, r.stdout as String, r.stderr as String);
    }
    final diagnostics = parseCfeDiagnostics('${out.stdout}\n${out.stderr}', source: 'dart2js', root: root);
    final ok = out.exitCode == 0;
    if (!ok && !diagnostics.any((d) => d.isError)) {
      diagnostics.add(Diagnostic(source: 'dart2js', severity: Severity.error, message: 'dart2js failed.\n${out.stdout}${out.stderr}'.trim()));
    }
    return WebCompileResult(success: ok, diagnostics: diagnostics, elapsed: sw.elapsed, detail: 'whole program');
  }

  Future<ProcessOutput> _compileInBatch() async {
    var reader = _reader;
    if (reader == null || reader.exited) {
      final cmd = sdk.dart2jsCommand;
      final p = await Process.start(cmd.first, [...cmd.skip(1), '--batch'], workingDirectory: root);
      _process = p;
      reader = _reader = _BatchReader(p);
    }
    final result = reader.next();
    _process!.stdin.writeln(_args.map(quoteBatchArg).join(' '));
    final out = await result;
    if (out.exitCode == 2) {
      // Crash: start a fresh process next time.
      final p = _process;
      _process = null;
      _reader = null;
      if (p != null) unawaited(killProcessTree(p, signal: ProcessSignal.sigkill));
    }
    return out;
  }

  @override
  Future<CompiledAsset?> asset(String path) async {
    if (!path.startsWith(entryUrlPath)) return null;
    final rel = path.substring(1);
    if (!isSafeRelativePath(rel)) return null;
    final file = File(normalizePath('$_outRoot/$rel'));
    if (!rel.endsWith('.js.map')) return CompiledAsset.fromFile(file);
    return sourceMapWithContents(file,
        root: root, sdkRoot: sdk.root, packages: PackageConfig.load(File(packagesFile)));
  }

  @override
  Future<void> dispose() async {
    final p = _process;
    _process = null;
    _reader = null;
    if (p == null) return;
    await p.stdin.close();
    try {
      await p.exitCode.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      await killProcessTree(p, signal: ProcessSignal.sigkill);
    }
  }
}

/// Quotes an argument for dart2js' batch line splitter.
String quoteBatchArg(String arg) {
  if (arg.isNotEmpty && !arg.contains(RegExp(r'''[\s"'\\]'''))) return arg;
  return '"${arg.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
}

/// Reads one batch compilation result at a time from a `--batch` process.
class _BatchReader {
  _BatchReader(Process p) {
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      final m = RegExp(r'^>>> TEST (OK|FAIL|CRASH)').firstMatch(line);
      if (m != null) {
        _status = switch (m[1]) { 'OK' => 0, 'FAIL' => 1, _ => 2 };
        _maybeComplete();
      } else {
        _out.writeln(line);
      }
    }, onDone: _onExit);
    p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      if (line.startsWith('>>> EOF STDERR')) {
        _stderrDone = true;
        _maybeComplete();
      } else {
        _err.writeln(line);
      }
    });
  }

  final StringBuffer _out = StringBuffer();
  final StringBuffer _err = StringBuffer();
  int? _status;
  bool _stderrDone = false;
  bool exited = false;
  Completer<ProcessOutput>? _pending;

  Future<ProcessOutput> next() {
    _out.clear();
    _err.clear();
    _status = null;
    _stderrDone = false;
    return (_pending = Completer<ProcessOutput>()).future;
  }

  void _maybeComplete() {
    final status = _status;
    if (status == null || !_stderrDone) return;
    final p = _pending;
    _pending = null;
    p?.complete(ProcessOutput(status, _out.toString(), _err.toString()));
  }

  void _onExit() {
    exited = true;
    final p = _pending;
    _pending = null;
    p?.complete(ProcessOutput(2, _out.toString(), '${_err}dart2js batch process exited.'));
  }
}

class Dart2WasmCompiler implements WebCompiler {
  Dart2WasmCompiler({
    required String root,
    required String entry,
    required String webDir,
    required String outDir,
    required this.sdk,
    required this.packagesFile,
    String? source,
    this.environment = const {},
    this.optimizationLevel = 0,
  })  : root = normalizePath(root),
        entry = normalizePath(entry),
        source = normalizePath(source ?? entry),
        webDir = normalizePath(webDir),
        outDir = normalizePath(outDir);

  final String root;
  final String entry;
  final String webDir;
  final String outDir;
  final DartSdk sdk;
  final String packagesFile;

  /// The library to compile, when it is not [entry] itself (which names the
  /// script of the page).
  final String source;

  /// The constants of `String.fromEnvironment`.
  final Map<String, String> environment;
  final int optimizationLevel;
  final String _instance = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  static const String urlPrefix = '/__ngx/wasm/';

  @override
  String get name => 'dart2wasm';

  @override
  String get entryUrlPath => '/${_relTo(entry, webDir)}.js';

  String get _out => joinPath(outDir, 'dart2wasm');

  @override
  Future<WebCompileResult> start() => recompile(const {});

  @override
  Future<WebCompileResult> recompile(Set<String> changedFiles) async {
    final sw = Stopwatch()..start();
    Directory(_out).createSync(recursive: true);
    final r = await runTool(
      sdk.dart,
      [
        'compile',
        'wasm',
        // The library may be generated in .dart_tool (localized entries), where
        // newer SDKs do not look for the package configuration of the package.
        '--packages=$packagesFile',
        '-O$optimizationLevel',
        '--enable-asserts',
        ...defineArguments(environment),
        '-o',
        joinPath(_out, 'main.wasm'),
        source,
      ],
      workingDirectory: root,
    );
    final text = '${r.stdout}\n${r.stderr}';
    final diagnostics = parseCfeDiagnostics(text, source: 'dart2wasm', root: root);
    final ok = r.exitCode == 0;
    if (!ok && !diagnostics.any((d) => d.isError)) {
      diagnostics.add(Diagnostic(source: 'dart2wasm', severity: Severity.error, message: 'dart compile wasm failed.\n$text'.trim()));
    }
    return WebCompileResult(success: ok, diagnostics: diagnostics, elapsed: sw.elapsed, detail: 'whole program');
  }

  @override
  Future<CompiledAsset?> asset(String path) async {
    if (path == entryUrlPath) {
      return CompiledAsset.text(bootstrapScript, contentType: contentTypeFor('x.js'), etag: '"wasm-boot-$_instance"');
    }
    if (!path.startsWith(urlPrefix)) return null;
    final name = path.substring(urlPrefix.length);
    if (name != 'main.mjs' && name != 'main.wasm' && name != 'main.wasm.map') return null;
    final file = File(joinPath(_out, name));
    if (name != 'main.wasm.map') return CompiledAsset.fromFile(file);
    return sourceMapWithContents(file,
        root: root, sdkRoot: sdk.root, packages: PackageConfig.load(File(packagesFile)));
  }

  /// Loads the module produced by `dart compile wasm` (needs a browser with
  /// WasmGC) and runs main().
  String get bootstrapScript => '''
// Generated by ngx serve (dart2wasm development bootstrap).
(async function () {
  var base = ${jsonEncode(urlPrefix)};
  var loader = await import(base + 'main.mjs');
  var app = await loader.compileStreaming(fetch(base + 'main.wasm'));
  var instance = await app.instantiate({});
  instance.invokeMain();
})();
''';

  @override
  Future<void> dispose() async {}
}

String _relTo(String path, String dir) => relativePathWithin(path, dir) ?? toPosixPath(path);
