// DDC (dartdevc) development compilation through a resident
// frontend_server with `--target dartdevc`: the same incremental pipeline
// as Flutter web's debug mode, without build_runner.
//
//  - The SDK module `dart_sdk.js` is compiled once per SDK version with the
//    dartdevc snapshot (`--compile-sdk`) and cached for all the projects of
//    the user ([sharedSdkCacheDir]), in `ddc_sdk/<key>/`.
//  - frontend_server compiles the app to one AMD module per library (or
//    library cycle). After a change only invalidated libraries and their
//    dependents are recompiled; the modules live in memory and are served
//    from there.
//  - `/main.dart.js` (the script index.html already loads) becomes a small
//    bootstrap: it loads require.js from the SDK, then dart_sdk, then the
//    entry module, and calls main(). The stack traces that Dart prints in the
//    browser are mapped back to Dart with the SDK's stack trace mapper.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../paths.dart';
import 'diagnostics.dart';
import 'frontend_server.dart';
import 'mime.dart';
import 'processes.dart';
import 'web_compiler.dart';

// TODO(serve): hot reload of the Dart code. Dart 3.6's DDC only has the
// AMD/`ddc` module formats; stateful hot reload on the web needs the DDC
// library-bundle format and the `reload` support that newer SDKs add to
// frontend_server. A change of more than templates and styles reloads the page
// (modules are revalidated with ETags, so only changed ones are downloaded).

/// URL prefix of everything DDC serves (modules, SDK, require.js, sources).
const String ddcUrlPrefix = '/__ngx/ddc/';

/// Where the sources of the SDK are, below [ddcUrlPrefix].
const String _sdkSources = 'dart-sdk/';

/// Multi-root scheme under which the package root is exposed to the
/// compiler, so module names are root-relative (`web/main.dart`).
const String appScheme = 'org-dartlang-app';

class _Module {
  _Module(this.code, this.map, this.etag);
  final Uint8List code;
  final Uint8List? map;
  final String etag;
}

class DdcCompiler implements WebCompiler {
  DdcCompiler({
    required String root,
    required String entry,
    required String webDir,
    required String outDir,
    required this.sdk,
    required this.packagesFile,
    String? source,
    this.environment = const {},
    String? sdkCacheDir,
    this.log = _noLog,
  })  : root = normalizePath(root),
        entry = normalizePath(entry),
        source = normalizePath(source ?? entry),
        webDir = normalizePath(webDir),
        outDir = normalizePath(outDir),
        sdkCacheDir = normalizePath(sdkCacheDir ?? joinPath(outDir, 'ddc_sdk')),
        _packages = PackageConfig.load(File(packagesFile));

  /// Absolute, symlink-resolved package root.
  final String root;

  /// Absolute path of the web entrypoint (`<root>/web/main.dart`).
  final String entry;
  final String webDir;

  /// Scratch directory (`.dart_tool/ngx/serve`).
  final String outDir;
  final DartSdk sdk;
  final String packagesFile;

  /// The library to compile, when it is not [entry] itself (which names the
  /// script of the page).
  final String source;

  /// The constants of `String.fromEnvironment`.
  final Map<String, String> environment;

  /// Where the compiled `dart_sdk.js` is cached: [sharedSdkCacheDir], or by
  /// default `<outDir>/ddc_sdk`.
  final String sdkCacheDir;
  final void Function(String) log;
  final PackageConfig _packages;

  FrontendServerClient? _fs;
  final Map<String, _Module> _modules = {};

  /// Whether [_modules] hold a build without errors (then a compilation
  /// from scratch with errors, after the compiler crashed, does not replace
  /// them: the last good build stays served).
  bool _servingGoodBuild = false;
  final Set<String> _pending = {};
  bool _accepted = false;
  int _etagCounter = 0;
  File? _sdkJs;
  Future<File>? _sdkFuture;
  CompiledAsset? _sdkMap;
  final String _instance = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  @override
  String get name => 'ddc';

  String get _entryRel => _rel(source);
  String get entryModule => _entryRel;
  String get entryUri => '$appScheme:///$_entryRel';

  @override
  String get entryUrlPath => '/${_relTo(entry, webDir)}.js';

  /// Number of modules currently held in memory.
  int get moduleCount => _modules.length;

  String _rel(String path) => _relTo(path, root);
  static String _relTo(String path, String dir) => relativePathWithin(path, dir) ?? toPosixPath(path);

  @override
  Future<WebCompileResult> start() async {
    final sw = Stopwatch()..start();
    _sdkFuture ??= DdcSdkCache(sdk, sdkCacheDir, log: log).ensure();
    final result = await _compileFromScratch(sw);
    try {
      _sdkJs = await _sdkFuture!;
    } on Object catch (e) {
      _sdkFuture = null;
      return WebCompileResult(
        success: false,
        elapsed: sw.elapsed,
        diagnostics: [Diagnostic(source: 'ddc', severity: Severity.error, message: 'Could not compile the DDC SDK module: $e')],
      );
    }
    return result;
  }

  Future<WebCompileResult> _compileFromScratch(Stopwatch sw) async {
    final dir = Directory(joinPath(outDir, 'ddc'))..createSync(recursive: true);
    _accepted = false;
    _pending.clear();
    _fs = await FrontendServerClient.start(
      aotRuntime: sdk.aotRuntime,
      snapshot: sdk.snapshot('frontend_server_aot.dart.snapshot'),
      workingDirectory: root,
      args: [
        // A folder path (frontend_server converts it to a URI).
        '--sdk-root=${sdk.internal}${Platform.pathSeparator}',
        // A URI resolved against the SDK root: a Windows path such as
        // `C:/...` would be read as a URI with the scheme `c`.
        '--platform=${Uri.file(joinPath(sdk.internal, 'ddc_outline.dill'))}',
        '--target=dartdevc',
        '--dartdevc-module-format=amd',
        '--packages=$packagesFile',
        '--output-dill=${joinPath(dir.path, 'app.dill')}',
        '--incremental',
        '--filesystem-scheme=$appScheme',
        '--filesystem-root=$root',
        '--no-print-incremental-dependencies',
        ...defineArguments(environment),
      ],
    );
    final r = await _fs!.compile(entryUri);
    return _finish(r, sw, full: true);
  }

  /// URIs under which the compiler may know [path]: file URI, app-scheme URI
  /// (files under the root) and package URI.
  List<String> urisFor(String path) {
    final uris = <String>[Uri.file(path).toString()];
    final rel = relativePathWithin(path, root);
    if (rel != null && rel.isNotEmpty) uris.add('$appScheme:///$rel');
    final pkg = _packages.packageUriFor(path);
    if (pkg != null) uris.add(pkg.toString());
    return uris;
  }

  @override
  Future<WebCompileResult> recompile(Set<String> changedFiles) async {
    final sw = Stopwatch()..start();
    final fs = _fs;
    if (fs == null) {
      // Not started, or the compiler crashed: start over.
      return start();
    }
    for (final f in changedFiles) {
      if (f.endsWith('.dart')) _pending.addAll(urisFor(f));
    }
    if (_pending.isEmpty && _accepted) {
      return WebCompileResult(success: true, elapsed: sw.elapsed, detail: 'no Dart changes');
    }
    final r = await fs.recompile(entryUri, _pending);
    return _finish(r, sw, full: !_accepted);
  }

  /// Applies a compile/recompile answer.
  ///
  /// - Crash (no output, or the process exited, e.g. DDC of Dart 3.6
  ///   throwing `Unsupported invalid type` on some invalid code): reported
  ///   as a build error with the diagnostics printed before it and the
  ///   compiler's stderr; the process is discarded, the served modules are
  ///   kept, and the next recompile starts a fresh compiler.
  /// - Errors in an incremental compile: the delta is rejected, so the
  ///   compiler and the served modules stay at the last good state; the
  ///   invalidated URIs are kept and sent again with the next recompile.
  /// - Errors in the initial compile: accepted anyway. There is no earlier
  ///   state to return to (rejecting it leaves frontend_server unable to
  ///   recompile), and DDC still emits every module, with erroneous code
  ///   compiled to throws; later recompiles patch it. When a good build is
  ///   being served (a compiler restarted after a crash), the compiler is
  ///   discarded instead and the next change compiles from scratch again,
  ///   until it succeeds.
  Future<WebCompileResult> _finish(FrontendServerResult r, Stopwatch sw, {required bool full}) async {
    final fs = _fs!;
    final diagnostics = parseCfeDiagnostics(r.output, source: 'ddc', root: root);
    if (r.crashed) {
      _fs = null;
      await fs.quit();
      diagnostics.add(crashDiagnostic(r.exited ? r.stderr : fs.stderrTail, exitCode: r.exitCode, root: root));
      return WebCompileResult(success: false, diagnostics: diagnostics, elapsed: sw.elapsed);
    }
    final ok = r.errorCount == 0;
    if (!ok) {
      if (diagnostics.every((d) => !d.isError)) {
        diagnostics.add(Diagnostic(source: 'ddc', severity: Severity.error, message: '${r.errorCount} compile error(s).\n${fs.stderrTail}'.trim()));
      }
      if (_accepted) {
        await fs.reject();
        return WebCompileResult(success: false, diagnostics: diagnostics, elapsed: sw.elapsed);
      }
      if (_servingGoodBuild) {
        _fs = null;
        await fs.quit();
        return WebCompileResult(success: false, diagnostics: diagnostics, elapsed: sw.elapsed);
      }
    }
    final (n, changed) = _load(r.outputFile!);
    await fs.accept();
    _accepted = true;
    _servingGoodBuild = ok;
    _pending.clear();
    return WebCompileResult(
      success: ok,
      diagnostics: diagnostics,
      elapsed: sw.elapsed,
      detail: '$n module${n == 1 ? '' : 's'}${full ? '' : ' recompiled'}',
      changedModules: full || changed == null ? null : [for (final m in changed.keys) _urlPath(m)],
      changedViews: changed == null ? null : [for (final MapEntry(:key, :value) in changed.entries) if (value) _urlPath(key)],
    );
  }

  static String _urlPath(String module) => '$ddcUrlPrefix$module.lib.js';

  /// Loads the JS written next to [dill] (`.json` manifest, `.sources`,
  /// `.map`) into memory. Returns the number of modules, and those whose code
  /// is another one, with whether ngx generates their libraries (null when one
  /// has both kinds of libraries).
  (int, Map<String, bool>?) _load(String dill) {
    final manifestFile = File('$dill.json');
    if (!manifestFile.existsSync()) return (0, const {});
    Map<String, bool>? changed = {};
    final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, Object?>;
    final code = File('$dill.sources').readAsBytesSync();
    final mapFile = File('$dill.map');
    final maps = mapFile.existsSync() ? mapFile.readAsBytesSync() : null;
    for (final e in manifest.entries) {
      final info = e.value as Map<String, Object?>;
      final c = (info['code'] as List).cast<int>();
      final m = (info['sourcemap'] as List?)?.cast<int>();
      var name = e.key.startsWith('/') ? e.key.substring(1) : e.key;
      if (name.endsWith('.lib.js')) name = name.substring(0, name.length - '.lib.js'.length);
      final text = Uint8List.sublistView(code, c[0], c[1]);
      // The compiler also writes the modules that import a changed one.
      if (_modules[name] case final before? when !_sameBytes(before.code, text)) {
        final isGenerated = _isGenerated(text);
        isGenerated == null ? changed = null : changed?[name] = isGenerated;
      }
      _modules[name] = _Module(
        text,
        maps == null || m == null ? null : Uint8List.sublistView(maps, m[0], m[1]),
        '"ddc-$_instance-${_etagCounter++}"',
      );
    }
    return (manifest.length, changed);
  }

  @override
  Future<CompiledAsset?> asset(String path) async {
    if (path == entryUrlPath) {
      return CompiledAsset.text(bootstrapScript(), contentType: contentTypeFor('x.js'), etag: '"ddc-boot-$_instance"');
    }
    if (!path.startsWith(ddcUrlPrefix)) return null;
    final rel = path.substring(ddcUrlPrefix.length);
    switch (rel) {
      case 'require.js':
        return CompiledAsset.fromFile(File(joinPath(sdk.root, 'lib/dev_compiler/amd/require.js')));
      case 'stack_trace_mapper.js':
        return CompiledAsset.fromFile(File(joinPath(sdk.root, 'lib/dev_compiler/web/dart_stack_trace_mapper.js')));
      case 'dart_sdk.js':
      case 'dart_sdk.js.map':
        final js = _sdkJs ?? await _sdkFuture;
        if (js == null) return null;
        if (rel == 'dart_sdk.js') return CompiledAsset.fromFile(js);
        return _sdkMap ??= CompiledAsset.bytes(servedSdkMap(File('${js.path}.map'), sdk.root),
            contentType: contentTypeFor(rel), etag: '"ddc-sdk-map-$_instance"');
    }
    if (rel.startsWith(_sdkSources) && rel.endsWith('.dart')) {
      final source = rel.substring(_sdkSources.length);
      return isSafeRelativePath(source) ? CompiledAsset.fromFile(File(joinPath(sdk.root, source))) : null;
    }
    if (rel.endsWith('.lib.js.map')) {
      final m = _modules[rel.substring(0, rel.length - '.lib.js.map'.length)];
      final map = m?.map;
      if (map == null) return null;
      return CompiledAsset.bytes(map, contentType: contentTypeFor(rel), etag: m!.etag);
    }
    if (rel.endsWith('.js')) {
      final base = rel.substring(0, rel.length - '.js'.length);
      final m = _modules[base.endsWith('.lib') ? base.substring(0, base.length - '.lib'.length) : base];
      if (m != null) return CompiledAsset.bytes(m.code, contentType: contentTypeFor(rel), etag: m.etag);
      return null;
    }
    // Dart sources referenced by the source maps.
    if (rel.endsWith('.dart') && isSafeRelativePath(rel)) {
      String? file;
      if (rel.startsWith('packages/')) {
        final slash = rel.indexOf('/', 'packages/'.length);
        if (slash > 0) file = _packages.resolve(rel.substring('packages/'.length, slash), rel.substring(slash + 1));
      } else {
        file = normalizePath('$root/$rel');
      }
      if (file != null) return CompiledAsset.fromFile(File(file));
    }
    return null;
  }

  /// The script served at [entryUrlPath].
  String bootstrapScript() {
    final prefix = jsonEncode(ddcUrlPrefix);
    final module = jsonEncode(entryModule);
    final uri = jsonEncode(entryUri);
    final sdkLibraries = jsonEncode('${_sdkSources}lib/');
    return '''
// Generated by ngx serve (DDC development bootstrap).
(function () {
  'use strict';
  var base = $prefix, entry = $module, entryUri = $uri;
  var ownUrl = document.currentScript && document.currentScript.src;
  function moduleOf(file) { return decodeURI(file.split('?')[0]).replace(/(\\.lib)?\\.js\$/, ''); }
  // The running version of a module and the new one, which is loaded next to it
  // with the same modules of the application (see the client of `ngx serve`).
  window.ngxModuleVersions = function (path, version) {
    var module = moduleOf(path.slice(base.length));
    // Not loaded yet (a deferred library): it will be the new one.
    if (!requirejs.defined(module)) return Promise.resolve([{}, {}]);
    return new Promise(function (resolve, reject) {
      requirejs([path + '?ngx_v=' + version], function (next) {
        var now = requirejs(module);
        readDefinitions(now);
        forgetTearoffs(module);
        readDefinitions(next);
        resolve([now, next]);
      }, reject);
    });
  };
  // Newer SDKs keep the constant tear-offs, as the factories of the definitions
  // are, by the names of their library and class: the definitions of the new
  // version would have the functions of the one that was read first. Reading a
  // definition makes its constants.
  function readDefinitions(libraries) {
    Object.keys(libraries).forEach(function (library) {
      Object.getOwnPropertyNames(libraries[library]).forEach(function (name) {
        if (/NgDef\$/.test(name)) libraries[library][name];
      });
    });
  }
  function forgetTearoffs(module) {
    var dart = requirejs('dart_sdk').dart, cache = dart.tearoffCache;
    if (!cache) return;
    var uris = Object.keys(dart.getModuleLibraries(module) || {});
    Array.from(cache.keys()).forEach(function (label) {
      if (uris.some(function (uri) { return String(label).indexOf(uri + ':') === 0; })) cache.delete(label);
    });
  }
  // Dart asks for the source map of each script in a stack trace it prints. The
  // frames of a script without one stay as they are, and those that a map does
  // not map (the loader's) are left out.
  function mapStackTraces(sdk) {
    var mapper = window.\$dartStackTraceUtility, prefix = new URL(base, location.href).href;
    if (!mapper) return;
    var sdkMap = null, emptyMap = '{"version":3,"sources":[],"names":[],"mappings":""}';
    (window.\$dartLoader = window.\$dartLoader || {}).rootDirectories = [prefix.slice(0, -1)];
    mapper.setSourceMapProvider(function (url) {
      if (url === ownUrl) return emptyMap;
      if (url.indexOf(prefix) !== 0) return null;
      var module = moduleOf(url.slice(prefix.length));
      return module === 'dart_sdk' ? sdkMap : sdk.dart.getSourceMap(module) || emptyMap;
    });
    // The module of the SDK does not have its map.
    fetch(base + 'dart_sdk.js.map').then(function (r) { return r.ok ? r.text() : null; }).then(function (text) {
      if (text) sdkMap = text.split('"' + base + $sdkLibraries).join('"dart:');
    }, function () {});
  }
  function boot() {
    requirejs.config({ baseUrl: base, waitSeconds: 0 });
    requirejs(['dart_sdk'], function (sdk) {
      mapStackTraces(sdk);
      // The settings of the runtime; newer SDKs dropped some of them, whose
      // value is fixed there.
      function set(library, name, value) {
        if (library && typeof library[name] === 'function') library[name](value);
      }
      set(sdk.dart, 'setStartAsyncSynchronously', true);
      set(sdk._debugger, 'registerDevtoolsFormatter');
      set(sdk.dart, 'nativeNonNullAsserts', true);
      requirejs([entry], function () {
        var libs = sdk.dart.getModuleLibraries(entry);
        var lib = libs && libs[entryUri];
        if (!lib || typeof lib.main !== 'function') throw new Error('ngx serve: no main() in ' + entryUri);
        lib.main();
      });
    });
  }
  function load(name, next) {
    var s = document.createElement('script');
    s.src = base + name;
    s.onload = next;
    document.head.appendChild(s);
    return s;
  }
  if (window.requirejs) { boot(); return; }
  // The mapper first: it is an anonymous script to require.js. The application
  // runs without it too.
  var loader = function () { load('require.js', boot); };
  load('stack_trace_mapper.js', loader).onerror = loader;
})();
''';
  }

  @override
  Future<void> dispose() async {
    await _fs?.quit();
    _fs = null;
    _modules.clear();
  }
}

void _noLog(String _) {}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether ngx generates the libraries of the module [code]: those it
/// registers at its end (`dart.trackLibraries("<module>", {"<uri>": ...`).
/// Null when it generates some of them only, or the code does not tell.
bool? _isGenerated(Uint8List code) {
  final text = utf8.decode(code, allowMalformed: true);
  final at = text.lastIndexOf('.trackLibraries(');
  if (at < 0) return null;
  final start = text.indexOf('{', at), end = text.indexOf('}', at);
  if (start < 0 || end < start) return null;
  final generated = {
    for (final m in RegExp(r'"([^"]+)"\s*:').allMatches(text.substring(start, end))) m[1]!.endsWith('.ngx.dart'),
  };
  return generated.length == 1 ? generated.single : null;
}

/// The source map [map] of `dart_sdk.js`, with the sources of the SDK at
/// [sdkRoot] where the server has them: they are paths of this machine, relative
/// to the directory the module was compiled in.
Uint8List servedSdkMap(File map, String sdkRoot) {
  final json = jsonDecode(map.readAsStringSync()) as Map<String, Object?>;
  final base = map.absolute.parent.uri;
  json['sources'] = [
    for (final source in (json['sources'] as List).cast<String?>())
      switch (source == null ? null : base.resolve(source)) {
        final uri? when uri.isScheme('file') => switch (relativePathWithin(uri.toFilePath(), sdkRoot)) {
            final path? => '$ddcUrlPrefix$_sdkSources$path',
            null => source,
          },
        _ => source,
      },
  ];
  return utf8.encode(jsonEncode(json));
}

/// The build error reporting a crash of frontend_server: the exception it
/// printed, the generated library it was compiling (`Encountered while
/// compiling <uri>`, with the source it is generated from) and its
/// [stderr] as context.
Diagnostic crashDiagnostic(String stderr, {int? exitCode, required String root}) {
  final lines = stderr.trim().split('\n');
  // The exception: the line after `Unhandled exception:`, else the first.
  final at = lines.indexWhere((l) => l.trim() == 'Unhandled exception:');
  final exception = at >= 0 && at + 1 < lines.length ? lines[at + 1].trim() : (lines.isEmpty ? '' : lines.first.trim());
  final b = StringBuffer('The DDC compiler (frontend_server) crashed${exitCode == null ? '' : ' (exit code $exitCode)'}');
  String? file;
  final m = RegExp(r'while compiling (\S+?)[,.]?(?:\s|$)').firstMatch(exception);
  if (m != null) {
    final compiled = relativizePath(m[1]!, root);
    if (compiled.endsWith('.ngx.dart')) {
      // Reported at the source whose templates the code is generated from.
      file = '${compiled.substring(0, compiled.length - '.ngx.dart'.length)}.dart';
      b.write(' while compiling the code generated from the templates of $file ($compiled)');
    } else {
      file = compiled;
      b.write(' while compiling $file');
    }
  }
  b.write(exception.isEmpty ? '.' : ': $exception');
  b.write(' It is restarted on the next change; the last good build is served until then.');
  // The top of the trace (the whole of it is rarely useful in an overlay).
  final context = lines.length > 16 ? [...lines.take(16), '...'].join('\n') : lines.join('\n');
  return Diagnostic(source: 'ddc', severity: Severity.error, message: b.toString(), file: file, context: context);
}

/// The directory of the `dart_sdk.js` modules that the projects of the user
/// share (see [userCacheDirectory]); null when it cannot be used, and each
/// project then keeps its own.
String? sharedSdkCacheDir({Map<String, String>? environment}) {
  final cache = userCacheDirectory(environment: environment);
  if (cache == null) return null;
  final dir = joinPath(cache, 'ddc_sdk');
  try {
    Directory(dir).createSync(recursive: true);
    // A directory of another user may exist and not be writable.
    Directory(dir).createTempSync('.probe-').deleteSync();
    return dir;
  } on FileSystemException {
    return null;
  }
}

/// Compiles and caches `dart_sdk.js` (the DDC SDK module) per SDK version.
class DdcSdkCache {
  DdcSdkCache(this.sdk, this.cacheDir, {this.log = _noLog});

  final DartSdk sdk;
  final String cacheDir;
  final void Function(String) log;

  /// Cache key: SDK version and location, module format and flags.
  String get key => fnv1a64('${sdk.version}|${sdk.root}|amd|sound|asserts|v1');

  Future<File> ensure() async {
    final dir = Directory(joinPath(cacheDir, key));
    final js = File(joinPath(dir.path, 'dart_sdk.js'));
    bool isComplete() => js.existsSync() && File('${js.path}.map').existsSync();
    if (isComplete()) return js;
    final sw = Stopwatch()..start();
    log('Compiling the DDC SDK module (once per SDK version)...');
    final tmp = Directory(joinPath(cacheDir, '.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}'))..createSync(recursive: true);
    final tmpJs = joinPath(tmp.path, 'dart_sdk.js');
    try {
      final r = await runTool(sdk.dart, [
        sdk.snapshot('dartdevc.dart.snapshot'),
        '--compile-sdk',
        '--no-summarize',
        '--modules=amd',
        '--libraries-file=${sdk.librariesSpec}',
        '-o',
        tmpJs,
        'dart:core',
      ]);
      if (r.exitCode != 0 || !File(tmpJs).existsSync()) {
        throw StateError('dartdevc --compile-sdk failed (${r.exitCode}):\n${r.stdout}${r.stderr}');
      }
      // Another server may have published it meanwhile, and be serving it.
      if (isComplete()) return js;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      // Atomic publish: concurrent servers never see a partial SDK.
      try {
        tmp.renameSync(dir.path);
      } on FileSystemException {
        if (!isComplete()) rethrow;
      }
      log('DDC SDK module ready in ${sw.elapsedMilliseconds} ms.');
      return js;
    } finally {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    }
  }
}
