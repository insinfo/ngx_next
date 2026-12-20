// Development compilation with DartForge (`ngx serve --compiler dartforge`),
// an experimental native Dart compiler (https://gitlab.com/insinfo/dartforge).
//
// The resident compiler (`dartforge dev <entry> -o <dir> --protocol`) is
// driven over stdin/stdout, one JSON object per line (`dfdev/1`):
//
//   <- {"t":"hello","protocol":"dfdev/1",...}
//   -> {"t":"compile","id":2,"changed":["/app/lib/a.dart"],"removed":[]}
//   <- {"t":"compiled","id":2,"success":true,"diagnostics":[...],
//       "changed":["packages/app/a.js"],"removed":[],"entry":"main.mjs"}
//   -> {"t":"end"}
//
// It writes one ES module per library to the output directory, changing only
// those whose code changed; a refused revision leaves there the last good
// one. `/main.dart.js` (the script index.html already loads) becomes a small
// bootstrap that imports the entry module.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../paths.dart';
import 'diagnostics.dart';
import 'mime.dart';
import 'web_compiler.dart';

/// URL prefix of the modules.
const String dartForgeUrlPrefix = '/__ngx/dartforge/';

/// The environment variable with the path of the `dartforge` executable.
const String dartForgeVariable = 'DARTFORGE';

/// The major version of the protocol this client speaks.
const String _protocol = 'dfdev/1';

/// The `dartforge` executable: [override] (`--dartforge`), the one of the
/// [dartForgeVariable] environment variable, or else the one on the `PATH`.
String findDartForge({String? override, Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final name = Platform.isWindows ? 'dartforge.exe' : 'dartforge';
  for (final (path, origin) in [(override, '--dartforge'), (env[dartForgeVariable], dartForgeVariable)]) {
    if (path == null || path.isEmpty) continue;
    final file = File(path);
    if (file.existsSync()) return file.absolute.path;
    throw StateError('$origin: "$path" does not exist.');
  }
  for (final dir in (env['PATH'] ?? '').split(Platform.isWindows ? ';' : ':')) {
    if (dir.isEmpty) continue;
    final file = File(joinPath(dir, name));
    if (file.existsSync()) return file.absolute.path;
  }
  throw StateError('--compiler dartforge needs the "$name" executable: put it on the PATH, or pass '
      '--dartforge <file> or the $dartForgeVariable environment variable.');
}

class DartForgeCompiler implements WebCompiler {
  DartForgeCompiler({
    required this.executable,
    required String root,
    required String entry,
    required String webDir,
    required String outDir,
    required this.sdk,
    required this.packagesFile,
    String? source,
    this.environment = const {},
    this.leadingArguments = const [],
  })  : root = normalizePath(root),
        entry = normalizePath(entry),
        source = normalizePath(source ?? entry),
        webDir = normalizePath(webDir),
        outDir = joinPath(normalizePath(outDir), 'dartforge');

  /// The `dartforge` executable, run with [leadingArguments] before its own.
  final String executable;
  final List<String> leadingArguments;
  final String root;
  final String entry;
  final String webDir;

  /// Where the modules are written.
  final String outDir;
  final DartSdk sdk;
  final String packagesFile;

  /// The library to compile, when it is not [entry] itself (which names the
  /// script of the page).
  final String source;

  /// The constants of `String.fromEnvironment`.
  final Map<String, String> environment;

  _Session? _session;

  /// The files changed since the last answer: sent again to a new process.
  final Set<String> _pending = {};
  final String _instance = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  /// The module to import, as named by the compiler.
  String _entryModule = 'main.mjs';
  bool _hasBuild = false;

  @override
  String get name => 'dartforge';

  @override
  String get entryUrlPath => '/${relativePathWithin(entry, webDir) ?? toPosixPath(entry)}.js';

  @override
  Future<WebCompileResult> start() {
    // Not the modules of an earlier server: they may be of another program.
    final dir = Directory(outDir);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    _hasBuild = false;
    return _compile();
  }

  @override
  Future<WebCompileResult> recompile(Set<String> changedFiles) {
    _pending.addAll(changedFiles.where((f) => f.endsWith('.dart')));
    if (_pending.isEmpty && _session != null) {
      return Future.value(WebCompileResult(success: true, detail: 'no Dart changes'));
    }
    return _compile();
  }

  Future<WebCompileResult> _compile() async {
    final sw = Stopwatch()..start();
    WebCompileResult failed(String message, [String context = '']) => WebCompileResult(
          success: false,
          elapsed: sw.elapsed,
          diagnostics: [
            Diagnostic(source: name, severity: Severity.error, message: message, context: context),
          ],
        );

    var session = _session;
    final fresh = session == null;
    if (session == null) {
      try {
        session = _session = await _Session.start(executable, [
          ...leadingArguments,
          'dev',
          source,
          '-o',
          outDir,
          '--protocol',
          '--packages',
          packagesFile,
          '--sdk',
          joinPath(sdk.root, 'lib'),
          ...defineArguments(environment),
        ], workingDirectory: root);
      } on ProcessException catch (e) {
        return failed('Cannot run DartForge ($executable): ${e.message}');
      }
      final hello = await session.hello;
      if (hello == null) return _exited(session, failed);
      if (hello['protocol'] != _protocol) {
        _session = null;
        await session.end();
        return failed('This version of DartForge (${hello['compiler']}) speaks "${hello['protocol']}", not "$_protocol".');
      }
    }
    // A new process reads everything.
    final sent = {..._pending};
    final answer = await session.compile(fresh
        ? const {}
        : {
            'changed': [for (final f in sent) if (File(f).existsSync()) f],
            'removed': [for (final f in sent) if (!File(f).existsSync()) f],
          });
    if (answer == null) return _exited(session, failed);
    if (answer['t'] != 'compiled') return failed('DartForge refused the request: ${answer['message']}');
    // Also when the revision was refused: DartForge remembers its files.
    _pending.removeAll(sent);
    final success = answer['success'] == true;
    final diagnostics = [
      for (final d in (answer['diagnostics'] as List? ?? const []).cast<Map<String, Object?>>()) _diagnostic(d),
    ];
    if (!success) {
      if (diagnostics.isEmpty) return failed('DartForge could not compile the application.', session.stderrTail);
      return WebCompileResult(success: false, diagnostics: diagnostics, elapsed: sw.elapsed);
    }
    _entryModule = answer['entry'] as String? ?? _entryModule;
    _hasBuild = true;
    final modules = (answer['changed'] as List? ?? const []).cast<String>();
    final removed = (answer['removed'] as List? ?? const []).isNotEmpty;
    final changed = modules.length;
    return WebCompileResult(
      success: true,
      diagnostics: diagnostics,
      elapsed: sw.elapsed,
      detail: '$changed module${changed == 1 ? '' : 's'}${fresh ? '' : ' recompiled'}',
      changedModules: fresh || removed ? null : [for (final m in modules) '$dartForgeUrlPrefix$m'],
    );
  }

  /// The process exited instead of answering: the next change starts another.
  WebCompileResult _exited(_Session session, WebCompileResult Function(String, [String]) failed) {
    _session = null;
    return failed(
        'DartForge exited with code ${session.exitCode}. It is restarted on the next change'
        '${_hasBuild ? '; the last good build is served until then' : ''}.',
        session.stderrTail.trim());
  }

  Diagnostic _diagnostic(Map<String, Object?> json) {
    final file = json['file'] as String?;
    // The text of the front end: the message, then the source line and the
    // caret.
    final rendered = (json['rendered'] as String? ?? '').split('\n');
    return Diagnostic(
      source: name,
      severity: json['severity'] == 'error' ? Severity.error : Severity.warning,
      message: json['message'] as String? ?? '',
      file: file == null ? null : relativizePath(file, root),
      line: json['line'] as int?,
      column: json['column'] as int?,
      code: json['code'] as String?,
      context: rendered.skip(1).join('\n'),
    );
  }

  @override
  Future<CompiledAsset?> asset(String path) async {
    if (path == entryUrlPath) {
      return CompiledAsset.text(bootstrapScript(),
          contentType: contentTypeFor('x.js'), etag: '"dartforge-boot-$_instance-$_hasBuild"');
    }
    if (!path.startsWith(dartForgeUrlPrefix)) return null;
    final rel = path.substring(dartForgeUrlPrefix.length);
    if (!isSafeRelativePath(rel)) return null;
    return CompiledAsset.fromFile(File(joinPath(outDir, rel)));
  }

  /// The script served at [entryUrlPath]: nothing until a build succeeds
  /// (the error overlay is all there is to see).
  String bootstrapScript() => _hasBuild
      ? '// Generated by ngx serve (DartForge development bootstrap).\n'
          'import(${jsonEncode('$dartForgeUrlPrefix$_entryModule')});\n'
      : '// Generated by ngx serve: the application has not been compiled yet.\n';

  @override
  Future<void> dispose() async {
    final session = _session;
    _session = null;
    await session?.end();
  }
}

/// A running `dartforge dev --protocol`. Its requests are serialized.
class _Session {
  _Session._(this._process) {
    final stdoutDone = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: (Object _) {})
        .asFuture<void>();
    final stderrDone = _process.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
      _stderr.write(s);
      if (_stderr.length > 64 * 1024) {
        final text = _stderr.toString();
        _stderr
          ..clear()
          ..write(text.substring(text.length - 32 * 1024));
      }
    }, onError: (Object _) {}).asFuture<void>();
    // The exit is reported through the pending request.
    _process.stdin.done.then((_) {}, onError: (Object _) {});
    _process.exitCode.then((code) async {
      await Future.wait([stdoutDone, stderrDone]).timeout(const Duration(seconds: 5), onTimeout: () => []);
      exitCode = code;
      if (!_hello.isCompleted) _hello.complete(null);
      _pending?.complete(null);
      _pending = null;
    });
  }

  static Future<_Session> start(String executable, List<String> arguments, {required String workingDirectory}) async =>
      _Session._(await Process.start(executable, arguments, workingDirectory: workingDirectory));

  final Process _process;
  final StringBuffer _stderr = StringBuffer();
  final Completer<Map<String, Object?>?> _hello = Completer();
  Completer<Map<String, Object?>?>? _pending;
  Future<void> _lock = Future<void>.value();
  int _id = 0;
  int? exitCode;

  String get stderrTail => _stderr.toString();

  /// The first message, or null when the process exited before it.
  Future<Map<String, Object?>?> get hello => _hello.future;

  void _onLine(String line) {
    final Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (message is! Map<String, Object?>) return;
    if (message['t'] == 'hello') {
      if (!_hello.isCompleted) _hello.complete(message);
    } else if (message['id'] == _id) {
      final pending = _pending;
      _pending = null;
      pending?.complete(message);
    }
  }

  /// The answer to a `compile` with the [files] fields, or null when the
  /// process exited.
  Future<Map<String, Object?>?> compile(Map<String, Object?> files) {
    final answer = _lock.then((_) {
      if (exitCode != null) return null;
      final pending = _pending = Completer<Map<String, Object?>?>();
      _send({'t': 'compile', 'id': ++_id, ...files});
      return pending.future;
    });
    _lock = answer.then((_) {});
    return answer;
  }

  void _send(Map<String, Object?> message) {
    try {
      _process.stdin.writeln(jsonEncode(message));
    } on Object {
      // The process exited: answered by its exit.
    }
  }

  /// Asks the compiler to stop, and kills it when it does not.
  Future<void> end({Duration timeout = const Duration(seconds: 2)}) async {
    if (exitCode != null) return;
    _send({'t': 'end'});
    try {
      await _process.exitCode.timeout(timeout);
    } on TimeoutException {
      _process.kill(ProcessSignal.sigkill);
      await _process.exitCode;
    }
  }
}
