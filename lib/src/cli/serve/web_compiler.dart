// Abstraction over the Dart-to-web compilers used by `ngx serve` (DDC via
// a resident frontend_server, dart2js in batch mode, dart2wasm, DartForge).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../paths.dart';
import 'diagnostics.dart';
import 'mime.dart';

/// Location of the Dart SDK whose tools the dev server drives.
class DartSdk {
  DartSdk(String root) : root = absolutePath(root);

  /// Absolute, normalized SDK directory.
  final String root;

  /// The SDK running this program, or the one at [override]. When this
  /// program is an AOT executable (not run by `dart`), the SDK of the `dart`
  /// on PATH is not guessed: pass `--dart-sdk`.
  static DartSdk detect({String? override}) {
    if (override != null) {
      final sdk = DartSdk(override);
      if (!sdk.isValid) throw StateError('ngx: "$override" is not a Dart SDK (no lib/_internal).');
      return sdk;
    }
    final exe = File(Platform.resolvedExecutable);
    final sdk = DartSdk(exe.parent.parent.path);
    if (sdk.isValid) return sdk;
    throw StateError('ngx: cannot locate the Dart SDK from ${exe.path}; pass --dart-sdk <dir>.');
  }

  bool get isValid => Directory(internal).existsSync() && Directory(_path('bin/snapshots')).existsSync();

  String _path(String rel) => joinPath(root, rel);

  String get _exe => Platform.isWindows ? '.exe' : '';
  String get dart => _path('bin/dart$_exe');

  /// The executable that runs a Dart program in a VM: `dartvm` on newer
  /// SDKs, else `dart`. On Windows (no exec()) `dart file.dart` starts
  /// `dartvm` as a separate process; running it directly saves that process
  /// and makes the child's pid the program's own.
  String get vm {
    final vm = _path('bin/dartvm$_exe');
    return File(vm).existsSync() ? vm : dart;
  }
  String get aotRuntime => _path('bin/dartaotruntime$_exe');
  String snapshot(String name) => _path('bin/snapshots/$name');

  /// Executable and leading arguments running dart2js the way
  /// `dart compile js` does: the AOT snapshot under `dartaotruntime` on
  /// newer SDKs, the JIT snapshot under `dart` on older ones. The
  /// `--invoker` flag is required since the bare entrypoint is deprecated.
  List<String> get dart2jsCommand {
    final aot = snapshot('dart2js_aot.dart.snapshot');
    if (File(aot).existsSync()) return [aotRuntime, aot, '--invoker=dart_cli'];
    return [dart, snapshot('dart2js.dart.snapshot'), '--invoker=dart_cli'];
  }
  String get internal => _path('lib/_internal');
  String get librariesSpec => _path('lib/libraries.json');

  String get version {
    final f = File(_path('version'));
    return f.existsSync() ? f.readAsStringSync().trim() : Platform.version.split(' ').first;
  }
}

/// The `-D` options that give a compiler, or a VM, the constants of
/// [environment].
List<String> defineArguments(Map<String, String> environment) => [
      for (final MapEntry(:key, :value) in environment.entries) '-D$key=$value',
    ];

/// A compiled (or generated) asset served from memory or from disk.
class CompiledAsset {
  CompiledAsset.bytes(Uint8List this.bytes, {required this.contentType, required this.etag}) : file = null;
  CompiledAsset.file(File this.file, {required this.contentType, required this.etag}) : bytes = null;

  factory CompiledAsset.text(String text, {required String contentType, required String etag}) =>
      CompiledAsset.bytes(Uint8List.fromList(utf8.encode(text)), contentType: contentType, etag: etag);

  /// From disk with an ETag derived from size and modification time;
  /// null if [file] does not exist.
  static CompiledAsset? fromFile(File file, {String? contentType}) {
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file) return null;
    return CompiledAsset.file(file, contentType: contentType ?? contentTypeFor(file.path), etag: fileEtag(stat));
  }

  final Uint8List? bytes;
  final File? file;
  final String contentType;

  /// Strong validator for `If-None-Match`.
  final String etag;
}

String fileEtag(FileStat stat) => '"f${stat.size.toRadixString(36)}-${stat.modified.microsecondsSinceEpoch.toRadixString(36)}"';

class WebCompileResult {
  WebCompileResult({required this.success, this.diagnostics = const [], this.elapsed = Duration.zero, this.detail = '', this.changedModules, List<String>? changedViews})
      : _changedViews = changedViews;

  final bool success;
  final List<Diagnostic> diagnostics;
  final Duration elapsed;

  /// Human readable detail for the terminal (e.g. "3 modules").
  final String detail;

  /// The URL paths of the ES modules whose code changed since the last
  /// successful compilation, when the page can import their new version next
  /// to the running one. Null when the compiler does not tell, or cannot.
  final List<String>? changedModules;

  final List<String>? _changedViews;

  /// Those of [changedModules] with the libraries ngx generates, which hold
  /// the views: what the page replaces when nothing else changed in the
  /// sources. The others then differ by the places in the sources only.
  ///
  /// Null when a module does not tell the two kinds of libraries apart: a
  /// generated library in an import cycle shares its module with others.
  List<String>? get changedViews {
    final modules = changedModules;
    if (_changedViews != null || modules == null) return _changedViews;
    return modules.every((m) => m.endsWith('.ngx.js')) ? modules : null;
  }
}

abstract class WebCompiler {
  /// `ddc`, `dart2js`, `dart2wasm` or `dartforge`.
  String get name;

  /// URL path of the script `index.html` loads (`/main.dart.js` for
  /// `web/main.dart`). It is the compiled program (dart2js) or a small
  /// bootstrap that loads it (DDC, dart2wasm).
  String get entryUrlPath;

  /// Starts the compiler and compiles the whole program.
  Future<WebCompileResult> start();

  /// Recompiles after [changedFiles] (absolute paths) changed. If the
  /// previous compilation failed, this recompiles everything still needed.
  Future<WebCompileResult> recompile(Set<String> changedFiles);

  /// The asset at URL [path], or null if this compiler does not own it.
  Future<CompiledAsset?> asset(String path);

  /// Stops child processes.
  Future<void> dispose();
}

/// Minimal reader of `.dart_tool/package_config.json` (no dependency on
/// package:package_config).
class PackageConfig {
  PackageConfig._(this.packages, this.localPackages);

  /// Package name to its absolute, normalized `lib/` directory (package
  /// URI root).
  final Map<String, String> packages;

  /// The names of the packages developed on this machine: the root package,
  /// its `path:` dependencies and the members of its workspace.
  final Set<String> localPackages;

  static PackageConfig load(File file) {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final base = file.absolute.uri;
    final map = <String, String>{};
    final local = <String>{};
    // Where pub downloads packages (hosted and git ones), and Flutter's SDK
    // packages; pub writes the locations since Dart 3.6.
    final shared = [
      for (final key in const ['pubCache', 'flutterRoot'])
        if (json[key] case final String uri) normalizePath(base.resolve(uri).toFilePath()),
    ];
    for (final p in (json['packages'] as List).cast<Map<String, Object?>>()) {
      final rootUri = Uri.parse(_dir(p['rootUri'] as String));
      final root = base.resolveUri(rootUri);
      // Pub writes the packages of its cache with absolute URIs.
      final isLocal = !rootUri.isAbsolute ||
          shared.isNotEmpty && !shared.any((dir) => isWithinPath(root.toFilePath(), dir));
      if (isLocal) local.add(p['name'] as String);
      final lib = root.resolve(_dir((p['packageUri'] as String?) ?? 'lib/'));
      map[p['name'] as String] = normalizePath(lib.toFilePath());
    }
    return PackageConfig._(map, local);
  }

  static String _dir(String s) => s.endsWith('/') ? s : '$s/';

  /// The `package:` URI for [absolutePath], or null.
  Uri? packageUriFor(String absolutePath) {
    for (final e in packages.entries) {
      final rel = relativePathWithin(absolutePath, e.value);
      if (rel != null && rel.isNotEmpty) return Uri(scheme: 'package', path: '${e.key}/$rel');
    }
    return null;
  }

  /// The file for `package:<name>/<path>`, or null (also when [path]
  /// would leave the package's directory).
  String? resolve(String name, String path) {
    final lib = packages[name];
    if (lib == null || !isSafeRelativePath(path)) return null;
    return normalizePath('$lib/$path');
  }
}

/// Output of a finished child process.
class ProcessOutput {
  ProcessOutput(this.exitCode, this.stdout, this.stderr);
  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Stable 64-bit FNV-1a hash (cache keys); no dependency on package:crypto.
String fnv1a64(String input) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final unit in utf8.encode(input)) {
    hash ^= unit;
    hash *= prime; // Wraps modulo 2^64 on the VM.
  }
  // Hex of the 64-bit two's complement value, as two unsigned halves.
  final high = (hash >> 32) & 0xFFFFFFFF;
  final low = hash & 0xFFFFFFFF;
  return '${high.toRadixString(16).padLeft(8, '0')}${low.toRadixString(16).padLeft(8, '0')}';
}
