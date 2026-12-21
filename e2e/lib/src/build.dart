import 'dart:io';

/// How an app is compiled and served.
enum Compiler { dart2js, dart2wasm }

/// Prod: `-Dngx.prod=true`, optimized. Dev: development mode (dev-mode
/// checks such as `checkNoChanges` and assertions), unoptimized. SSR: the
/// page is rendered by the app's server (`bin/server.dart`) and hydrated by
/// a prod client. SSG: the pages are prerendered by `ngx build`
/// (`lib/main.server.dart`, `outputMode: "static"`) and hydrated, the others
/// rendered by the client (`index.csr.html`); only for the apps with
/// [AppSpec.ssg]. Server: the server output of `ngx build` (`outputMode:
/// "server"`, the `server` configuration of the app's ngx.json): the AOT
/// executable of the app's server (`ssr.entry`, with Angular's engine)
/// serves everything, the routes rendered on request or prerendered, and the
/// harness proxies every request (but the API) to it; only for the apps with
/// [AppSpec.server]. ServerI18n: the server output of a localized application
/// (`ngx build -c production,server-i18n`: `localize` with the source locale
/// and French), one executable rendering each locale in its own isolate,
/// behind the same proxy; only the flows that name it run (its pages are in
/// `/<locale>/`); only for the apps with [AppSpec.serverI18n].
enum Mode { prod, dev, ssr, ssg, server, serverI18n }

class Variant {
  const Variant(this.compiler, this.mode);
  final Compiler compiler;
  final Mode mode;

  String get name => '${compiler.name}-${mode.name}';

  static const all = [
    Variant(Compiler.dart2js, Mode.prod),
    Variant(Compiler.dart2js, Mode.dev),
    Variant(Compiler.dart2wasm, Mode.prod),
    Variant(Compiler.dart2wasm, Mode.dev),
    Variant(Compiler.dart2js, Mode.ssr),
    Variant(Compiler.dart2wasm, Mode.ssr),
    Variant(Compiler.dart2js, Mode.ssg),
    Variant(Compiler.dart2js, Mode.server),
    Variant(Compiler.dart2js, Mode.serverI18n),
  ];

  /// The variant goldens are taken from; the others must match it.
  static const reference = Variant(Compiler.dart2js, Mode.prod);

  @override
  bool operator ==(Object other) => other is Variant && other.compiler == compiler && other.mode == mode;

  @override
  int get hashCode => Object.hash(compiler, mode);

  @override
  String toString() => name;
}

/// Whether the URL path [path] is that of a deferred part file of dart2js:
/// `main.dart.js_1.part.js` as dart2js names them, `chunk-<hash>.js` in the
/// application output of `ngx build` (the names of the Angular CLI).
bool isDeferredPartFile(String path) =>
    path.endsWith('.part.js') || RegExp(r'(^|/)chunk-[A-Z2-7]{8}\.js$').hasMatch(path);

class ProcessFailure implements Exception {
  ProcessFailure(this.what, this.result);
  final String what;
  final ProcessResult result;
  @override
  String toString() => '$what failed (exit ${result.exitCode}):\n${result.stdout}\n${result.stderr}';
}

/// The repository root (e2e/ is in it).
Directory repoRoot(Directory e2eRoot) => e2eRoot.parent;

Future<ProcessResult> _run(String what, List<String> args, {required String cwd, Map<String, String>? env}) async {
  final r = await Process.run(Platform.resolvedExecutable, args, workingDirectory: cwd, environment: env);
  if (r.exitCode != 0) throw ProcessFailure(what, r);
  return r;
}

/// `dart pub get` in [app] when its package config is missing or older
/// than its pubspec (offline first: every dependency is already in the
/// cache once ngx_next's own `pub get` ran).
Future<void> pubGet(Directory app) async {
  final config = File('${app.path}/.dart_tool/package_config.json');
  final pubspec = File('${app.path}/pubspec.yaml');
  if (config.existsSync() && config.lastModifiedSync().isAfter(pubspec.lastModifiedSync())) return;
  final offline = await Process.run(Platform.resolvedExecutable, ['pub', 'get', '--offline'], workingDirectory: app.path);
  if (offline.exitCode == 0) return;
  await _run('dart pub get', ['pub', 'get'], cwd: app.path);
}

class NgxBuildResult {
  NgxBuildResult(this.elapsed, this.output);
  final Duration elapsed;
  final String output;
}

/// `ngx build` of the app with this checkout's CLI (the app depends on it
/// by path), plus [extraArgs] (e.g. `--translation fr=...`).
Future<NgxBuildResult> ngxBuild(Directory repo, Directory app, {List<String> extraArgs = const []}) async {
  final sw = Stopwatch()..start();
  final r = await _run('ngx build', ['run', '${repo.path}/bin/ngx.dart', 'build', '--root', app.path, ...extraArgs],
      cwd: app.path);
  final out = '${r.stdout}${r.stderr}';
  if (RegExp(r'[1-9]\d* errors?').hasMatch(out.split('\n').where((l) => l.startsWith('ngx:')).join())) {
    throw ProcessFailure('ngx build', r);
  }
  return NgxBuildResult(sw.elapsed, out);
}

class CompileResult {
  CompileResult(this.dir, this.elapsed, this.bytes);
  final Directory dir;
  final Duration elapsed;

  /// Size of the compiled code (main script/module and part files).
  final int bytes;
}

/// Compiles `web/main.dart` of [app] for [variant] into [out], with the
/// app's `web/` files (minus Dart and Sass sources) and an `index.html`
/// whose `<!--e2e:scripts-->` marker is replaced by the loader of the
/// compiled code. [defines] are added `-D` flags.
///
/// The prod variants are the application output of `ngx build` of [repo]
/// (see [buildApplication]).
Future<CompileResult> compileApp(Directory app, Variant variant, Directory out,
    {List<String> defines = const [], required Directory repo, List<String> ngxBuildArgs = const []}) async {
  if (variant.mode == Mode.prod) {
    return buildApplication(repo, app, variant.compiler, out, defines: defines, ngxBuildArgs: ngxBuildArgs);
  }
  if (variant.mode == Mode.ssg) {
    return buildApplication(repo, app, variant.compiler, out,
        defines: [...defines, 'e2e.hydrate=true'],
        ngxBuildArgs: [...ngxBuildArgs, '--server', 'lib/main.server.dart', '--output-mode', 'static']);
  }
  if (variant.mode == Mode.serverI18n) {
    // The locales and their translations are those of the configuration:
    // not the locale (`-Dngx.locale`) nor the translations of the other
    // variants, whose generated code is generated again after the build.
    final built = await buildApplication(repo, app, variant.compiler, out,
        defines: [for (final d in defines) if (!d.startsWith('ngx.locale=')) d, 'e2e.hydrate=true', 'e2e.localize=true'],
        configurations: ['server-i18n']);
    await ngxBuild(repo, app, extraArgs: ngxBuildArgs);
    return built;
  }
  if (variant.mode == Mode.server) {
    return buildApplication(repo, app, variant.compiler, out,
        defines: [...defines, 'e2e.hydrate=true', 'e2e.server=true'],
        ngxBuildArgs: ngxBuildArgs,
        configurations: ['server']);
  }
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  final flags = <String>[
    ...defines.map((d) => '-D$d'),
    if (variant.mode != Mode.dev) '-Dngx.prod=true',
    if (variant.mode == Mode.ssr) '-De2e.hydrate=true',
  ];
  final List<String> args;
  final String loader;
  switch (variant.compiler) {
    case Compiler.dart2js:
      args = [
        'compile', 'js', ...flags,
        // -O1, not -O0: Dart 3.6's dart2js -O0 miscompiles `late final`
        // fields with an initializer (`isSentinel` folds to false, so the
        // getter returns the sentinel; see README.md).
        if (variant.mode == Mode.dev) ...['-O1', '--enable-asserts'] else '-O4',
        '-o', '${out.path}/main.dart.js', 'web/main.dart',
      ];
      loader = '<script defer src="/main.dart.js"></script>';
    case Compiler.dart2wasm:
      args = [
        'compile', 'wasm', ...flags,
        if (variant.mode == Mode.dev) ...['-O0', '--enable-asserts'] else '-O2',
        '-o', '${out.path}/main.wasm', 'web/main.dart',
      ];
      loader = '''
<script type="module">
  import {compileStreaming} from '/main.mjs';
  const app = await compileStreaming(fetch('/main.wasm'));
  const instance = await app.instantiate({});
  instance.invokeMain();
</script>''';
  }
  final sw = Stopwatch()..start();
  await _run('${variant.compiler.name} (${variant.mode.name})', args, cwd: app.path);
  final elapsed = sw.elapsed;
  final web = Directory('${app.path}/web');
  for (final f in web.listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(web.path.length + 1);
    if (rel.endsWith('.dart') || rel.endsWith('.scss') || rel.endsWith('.sass')) continue;
    final target = File('${out.path}/$rel')..parent.createSync(recursive: true);
    if (rel == 'index.html') {
      final html = f.readAsStringSync();
      if (!html.contains('<!--e2e:scripts-->')) throw StateError('${f.path} has no <!--e2e:scripts--> marker');
      target.writeAsStringSync(html.replaceFirst('<!--e2e:scripts-->', loader));
    } else {
      f.copySync(target.path);
    }
  }
  var bytes = 0;
  for (final f in out.listSync().whereType<File>()) {
    final n = f.path.split('/').last;
    if (n == 'main.dart.js' || n.endsWith('.part.js') || n == 'main.wasm' || n == 'main.mjs') bytes += f.lengthSync();
  }
  return CompileResult(out, elapsed, bytes);
}

/// The production build of [app] as it is published: `ngx build -c
/// production` (dart2js `-O4`, dart2wasm `-O2`, `-Dngx.prod=true`, minified
/// stylesheets, hashed names, critical CSS) with subresource integrity, into
/// [out] (`<out>/browser` is served). `index.html` has no script: the build
/// inserts it, as the Angular CLI does (the `<!--e2e:scripts-->` marker stays
/// as a comment).
///
/// The build generates the `*.ngx.dart` files with the production options;
/// they are generated again as [ngxBuild] does, for the other variants.
/// [configurations] of the app's ngx.json are applied after `production`.
Future<CompileResult> buildApplication(Directory repo, Directory app, Compiler compiler, Directory out,
    {List<String> defines = const [], List<String> ngxBuildArgs = const [], List<String> configurations = const []}) async {
  if (out.existsSync()) out.deleteSync(recursive: true);
  final sw = Stopwatch()..start();
  await _run('ngx build (${compiler.name}, production)', [
    'run', '${repo.path}/bin/ngx.dart', 'build', '--root', app.path, //
    '--browser', 'web/main.dart', '--output-path', out.path, '-c', ['production', ...configurations].join(','),
    '--compiler', compiler.name, '--subresource-integrity',
    ...defines.map((d) => '-D$d'), ...ngxBuildArgs,
  ], cwd: app.path);
  final elapsed = sw.elapsed;
  await ngxBuild(repo, app, extraArgs: ngxBuildArgs);
  final browser = Directory('${out.path}/browser');
  var bytes = 0;
  // The code of the application (of its first locale, when it is localized:
  // `<browser>/<locale>/`).
  var code = browser;
  if (!browser.listSync().any((e) => e is File && e.path.endsWith('.html'))) {
    code = browser.listSync().whereType<Directory>().firstOrNull ?? browser;
  }
  for (final f in code.listSync().whereType<File>()) {
    if (RegExp(r'\.(js|mjs|wasm)$').hasMatch(f.path)) bytes += f.lengthSync();
  }
  return CompileResult(browser, elapsed, bytes);
}

/// The server executable of the server output of `ngx build` ([Mode.server]):
/// `<out>/server/server`, answering the host of the harness (whose `Host`
/// header the harness forwards) and listening on a free port.
class ServerExecutable {
  ServerExecutable._(this._process, this.port, this.log);

  static Future<ServerExecutable> start(Directory out) async {
    final exe = File('${out.path}/server/server${Platform.isWindows ? '.exe' : ''}');
    if (!exe.existsSync()) throw StateError('no server executable: ${exe.path}');
    final p = await Process.start(exe.path, const [],
        environment: {'HOST': '127.0.0.1', 'PORT': '0', 'NG_ALLOWED_HOSTS': '127.0.0.1'});
    final log = StringBuffer();
    final out$ = p.stdout.transform(const SystemEncoding().decoder).asBroadcastStream();
    out$.listen(log.write);
    p.stderr.transform(const SystemEncoding().decoder).listen(log.write);
    final match = await out$
        .map((s) => RegExp(r'listening on http://[^\s/]+:(\d+)').firstMatch(s))
        .firstWhere((m) => m != null, orElse: () => null)
        .timeout(const Duration(seconds: 60));
    if (match == null) throw StateError('the server executable did not start:\n$log');
    return ServerExecutable._(p, int.parse(match.group(1)!), log);
  }

  final Process _process;
  final int port;

  /// What the server printed (render errors).
  final StringBuffer log;

  Future<void> stop() async {
    _process.kill();
    await _process.exitCode;
  }
}

/// The SSR process of an app (`dart run bin/server.dart`), rendering with
/// [indexHtml] as the document.
class SsrProcess {
  SsrProcess._(this._process, this.port, this.log);

  static Future<SsrProcess> start(Directory app, File indexHtml, {List<String> defines = const []}) async {
    // Compile once to a kernel snapshot so startup is fast and errors show.
    final dill = '${indexHtml.parent.parent.path}/server.dill';
    await _run('compile server', ['compile', 'kernel', ...defines.map((d) => '-D$d'), '-o', dill, 'bin/server.dart'],
        cwd: app.path);
    final p = await Process.start(Platform.resolvedExecutable, ['run', dill],
        workingDirectory: app.path, environment: {'PORT': '0', 'INDEX_HTML': indexHtml.path});
    final log = StringBuffer();
    final out = p.stdout.transform(const SystemEncoding().decoder).asBroadcastStream();
    out.listen(log.write);
    p.stderr.transform(const SystemEncoding().decoder).listen(log.write);
    final match = await out
        .map((s) => RegExp(r'listening on (\d+)').firstMatch(s))
        .firstWhere((m) => m != null, orElse: () => null)
        .timeout(const Duration(seconds: 60));
    if (match == null) throw StateError('SSR server did not start:\n$log');
    final port = int.parse(match.group(1)!);
    return SsrProcess._(p, port, log);
  }

  final Process _process;
  final int port;

  /// What the server printed (render errors).
  final StringBuffer log;

  Future<void> stop() async {
    _process.kill();
    await _process.exitCode;
  }
}
