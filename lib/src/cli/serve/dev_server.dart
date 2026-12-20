// The `ngx serve` development server: static files from web/, compiled
// output from the web compiler, live reload over SSE, CSS hot swap, an
// error overlay, SPA fallback and optional SSR proxying.
//
// Pipeline per batch of file changes:
//   1. CSS in web/  -> `css` event right away (hot swap, no reload); Sass
//                      and Less stylesheets served as CSS (stylesheets.dart) that
//                      read a changed file are recompiled and hot-swapped;
//   2. ngx build    -> incremental (Dart-only changes) or full;
//   3. web compiler -> recompile changed sources + generated files;
//   4. errors       -> `errors` event (overlay) and terminal output;
//      otherwise    -> `reload` event; SSR child restarted.
// Rebuilds are serialized; changes arriving meanwhile are batched into the
// next one. Requests for HTML and compiled assets wait for the running
// build, so a reload never sees half-built output.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../compiler/styles/style_options.dart' show StyleLanguage;
import '../media.dart' show isMediaOutput;
import '../paths.dart';
import '../template_maps.dart';
import 'build_step.dart';
import 'client_script.dart';
import 'diagnostics.dart';
import 'mime.dart';
import 'proxy.dart';
import 'sse.dart';
import 'ssr_process.dart';
import 'stylesheets.dart';
import 'watcher.dart';
import 'web_compiler.dart';

/// Paths are normalized ([normalizePath]): platform separators, no `.`
/// segments, so they compare equal to the paths the file watcher reports.
class ServeConfig {
  ServeConfig({
    required String root,
    required String webDir,
    required String entry,
    this.host = 'localhost',
    this.port = 4200,
    this.securityContext,
    List<String>? watchDirs,
    List<String> dependencyDirs = const [],
    Iterable<String> translationFiles = const [],
    this.debounce = const Duration(milliseconds: 40),
  })  : root = normalizePath(root),
        webDir = normalizePath(webDir),
        entry = normalizePath(entry),
        watchDirs = [
          for (final d in watchDirs ?? [joinPath(root, 'lib'), webDir, joinPath(root, 'bin')]) normalizePath(d),
        ],
        dependencyDirs = [for (final d in dependencyDirs) normalizePath(d)],
        translationFiles = {for (final f in translationFiles) normalizePath(f)};

  /// Absolute, symlink-resolved package root.
  final String root;

  /// Absolute directory served as `/`.
  final String webDir;

  /// Absolute web entrypoint (`web/main.dart`).
  final String entry;
  final String host;

  /// 0 picks a free port.
  final int port;

  /// Serves HTTPS with the certificate of this context.
  final SecurityContext? securityContext;
  String get scheme => securityContext == null ? 'http' : 'https';
  final List<String> watchDirs;

  /// The `lib/` directories of the packages this one depends on by path. Their
  /// changes recompile the app; their components are compiled by an `ngx watch`
  /// of their own.
  final List<String> dependencyDirs;

  /// The translations the template compiler reads.
  final Set<String> translationFiles;
  final Duration debounce;
}

/// Terminal output of the dev server.
class ServeLogger {
  const ServeLogger({this.quiet = false});
  final bool quiet;
  void info(String message) {
    if (!quiet) stdout.writeln(message);
  }

  void error(String message) {
    if (!quiet) stderr.writeln(message);
  }
}

class DevServer {
  DevServer({
    required this.config,
    required this.buildStep,
    required this.compiler,
    this.ssr,
    this.proxy,
    this.logger = const ServeLogger(),
    this.watch = true,
    DevStylesheets? stylesheets,
    TemplateDiagnosticMapper? templateDiagnostics,
  })  : stylesheets = stylesheets ?? DevStylesheets(root: config.root, webDir: config.webDir),
        templateDiagnostics = templateDiagnostics ?? TemplateDiagnosticMapper(config.root);

  final ServeConfig config;
  final NgxBuildStep buildStep;
  final WebCompiler compiler;
  final SsrProcess? ssr;

  /// Forwards requests to back ends (`--proxy-config`).
  final DevProxy? proxy;
  final ServeLogger logger;

  /// Sass and Less stylesheets served as compiled CSS.
  final DevStylesheets stylesheets;

  /// Watch the file system (tests may drive [onChanges] directly).
  final bool watch;

  /// Reports the web compiler's diagnostics in generated code at the
  /// template (see `template_maps.dart`).
  final TemplateDiagnosticMapper templateDiagnostics;

  /// The web compiler's [diagnostics], those in generated code located at
  /// the template they come from.
  /// They are also recorded for the language server
  /// (`writeTypeDiagnostics`).
  List<Diagnostic> _mapCompileDiagnostics(List<Diagnostic> diagnostics) {
    final mapped = templateDiagnostics.mapAll(diagnostics, templateErrors: _ngxDiagnostics);
    writeTypeDiagnostics(config.root, mapped);
    return mapped;
  }

  final SseHub _hub = SseHub();
  final String _instance = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  HttpServer? _http;
  SourceWatcher? _watcher;
  HttpClient? _proxy;
  int _build = 0;
  int _cssVersion = 0;
  List<Diagnostic> _ngxDiagnostics = const [];
  List<Diagnostic> _compileDiagnostics = const [];
  List<Diagnostic> _ssrDiagnostics = const [];
  Completer<void>? _busy;
  final Set<String> _queued = {};
  Future<void>? _draining;
  final StreamController<RebuildReport> _rebuilds = StreamController<RebuildReport>.broadcast();

  /// Changes after every build the browser must reload.
  String get buildId => '$_instance-$_build';

  /// Current diagnostics (template compiler, web compiler, SSR).
  List<Diagnostic> get diagnostics =>
      [..._ngxDiagnostics, ...stylesheets.diagnostics, ..._compileDiagnostics, ..._ssrDiagnostics];

  bool get hasErrors => diagnostics.any((d) => d.isError);

  /// One report per finished build (initial one included).
  Stream<RebuildReport> get rebuilds => _rebuilds.stream;

  Uri get url {
    final http = _http;
    if (http == null) throw StateError('DevServer not started');
    return Uri(scheme: config.scheme, host: config.host, port: http.port);
  }

  int get connectedClients => _hub.clientCount;

  /// Binds the HTTP server, then runs the initial build (requests wait for
  /// it), then starts watching.
  Future<Uri> start() async {
    final gate = _busy = Completer<void>();
    final tls = config.securityContext;
    _http = tls == null
        ? await HttpServer.bind(config.host, config.port)
        : await HttpServer.bindSecure(config.host, config.port, tls);
    _http!.autoCompress = false;
    // Dart forbids the frames of other origins, which the previews of editors
    // are. `ng serve` does not.
    _http!.defaultResponseHeaders.removeAll('x-frame-options');
    _http!.listen((req) {
      _handle(req).catchError((Object e, StackTrace st) {
        logger.error('ngx serve: error serving ${req.uri}: $e');
      });
    });
    try {
      await _initialBuild();
    } finally {
      _busy = null;
      gate.complete();
    }
    if (watch) {
      final w = _watcher = SourceWatcher(config.watchDirs,
          dependencyDirs: config.dependencyDirs, files: config.translationFiles, debounce: config.debounce);
      w.changes.listen(onChanges);
      w.start();
    }
    return url;
  }

  Future<void> _initialBuild() async {
    final sw = Stopwatch()..start();
    final ngx = await buildStep.build();
    _ngxDiagnostics = ngx.diagnostics;
    if (ngx.summary.isNotEmpty) logger.info(ngx.summary);
    stylesheets.buildGlobal();
    if (ssr != null) unawaited(_startSsr(restart: false));
    final compiled = await compiler.start();
    _compileDiagnostics = _mapCompileDiagnostics(compiled.diagnostics);
    _build++;
    final report = RebuildReport(
      elapsed: sw.elapsed,
      ngxElapsed: ngx.elapsed,
      compileElapsed: compiled.elapsed,
      compileDetail: compiled.detail,
      diagnostics: diagnostics,
      reloaded: false,
      initial: true,
    );
    _printDiagnostics();
    logger.info('ngx serve: initial ${compiler.name} build ${hasErrors ? 'failed' : 'done'} in ${sw.elapsedMilliseconds} ms '
        '(ngx ${ngx.elapsed.inMilliseconds} ms, ${compiler.name} ${compiled.elapsed.inMilliseconds} ms'
        '${compiled.detail.isEmpty ? '' : ', ${compiled.detail}'})');
    _rebuilds.add(report);
  }

  /// Queues changed absolute [paths] for the next rebuild (they are
  /// normalized, see [normalizePath]). The returned future completes when
  /// the queue has been drained.
  Future<void> onChanges(Set<String> paths) {
    _queued.addAll(paths.map(normalizePath));
    return _draining ??= () async {
      try {
        while (_queued.isNotEmpty) {
          final batch = Set<String>.of(_queued);
          _queued.clear();
          await _rebuild(batch);
        }
      } finally {
        _draining = null;
      }
    }();
  }

  Future<void> _rebuild(Set<String> paths) async {
    final sw = Stopwatch()..start();
    final hadErrors = hasErrors;

    // 1. Global stylesheets: hot swap first, before anything slow.
    final css = [
      for (final p in paths)
        if (p.endsWith('.css'))
          if (relativePathWithin(p, config.webDir) case final rel? when rel.isNotEmpty) rel,
    ];
    final swapped = {for (final rel in css) '/$rel', ...stylesheets.onChanges(paths)};
    for (final urlPath in swapped) {
      _hub.broadcast('css', {'path': urlPath, 'version': ++_cssVersion});
      logger.info('ngx serve: hot-swapped $urlPath');
    }

    final gate = _busy = Completer<void>();
    try {
      // 2. Template compiler (incremental: templates and styles invalidate
      //    the libraries that read them, as in `ngx watch`).
      final sources = {
        for (final p in paths)
          // Stylesheets can reference any file.
          if (!isMediaOutput(p, config.webDir)) p
      };
      var ngx = BuildStepResult();
      if (sources.isNotEmpty) {
        ngx = await buildStep.build(changedPaths: sources);
        _ngxDiagnostics = ngx.diagnostics;
      }

      // 3. Web compiler.
      final dartChanged = {for (final p in paths) if (p.endsWith('.dart')) p, ...ngx.changedOutputs};
      WebCompileResult? compiled;
      if (dartChanged.isNotEmpty) {
        // Also when the build fails, and the server is restarted later.
        ssr?.compiler?.invalidate(dartChanged);
        compiled = await compiler.recompile(dartChanged);
        _compileDiagnostics = _mapCompileDiagnostics(compiled.diagnostics);
      }
      final staticChanged = paths.any((p) => !p.endsWith('.dart') && !_isStylesheet(p) && isWithinPath(p, config.webDir) && !isMediaOutput(p, config.webDir));

      // 4. Report. Only template/web compile errors block the reload and
      //    the SSR restart (a broken SSR server must be restartable).
      var reloaded = false, updated = false;
      _onlyViews = _onlyViews && (ngx.onlyViewsChanged || sources.isEmpty);
      final buildFailed = [..._ngxDiagnostics, ..._compileDiagnostics].any((d) => d.isError);
      if (buildFailed) {
        _printDiagnostics();
        _hub.broadcast('errors', {'buildId': buildId, 'diagnostics': [for (final d in diagnostics) d.toJson()]});
      } else {
        if (dartChanged.isNotEmpty && ssr != null) unawaited(_startSsr(restart: true));
        final modules = _hotModules(compiled);
        if (modules != null && !staticChanged) {
          if (modules.isNotEmpty) {
            _build++;
            updated = true;
            _hub.broadcast('hot', {'buildId': buildId, 'modules': modules, 'version': _build});
          } else if (hadErrors || diagnostics.isNotEmpty) {
            _hub.broadcast('ok', {'buildId': buildId});
          }
        } else if (compiled != null || staticChanged || ngx.changedOutputs.isNotEmpty) {
          _build++;
          reloaded = true;
          _hub.broadcast('reload', {'buildId': buildId});
        } else if (hadErrors || diagnostics.isNotEmpty) {
          _hub.broadcast('ok', {'buildId': buildId});
        }
        for (final d in diagnostics) {
          logger.info(d.format());
        }
      }
      final what = compiled == null
          ? (swapped.isNotEmpty && !reloaded ? 'styles updated' : 'no recompilation needed')
          : '${compiler.name} ${compiled.elapsed.inMilliseconds} ms${compiled.detail.isEmpty ? '' : ', ${compiled.detail}'}';
      logger.info('ngx serve: ${buildFailed ? 'build failed' : 'rebuilt'} in ${sw.elapsedMilliseconds} ms '
          '(ngx ${ngx.elapsed.inMilliseconds} ms, $what)${reloaded ? ' - reloading' : updated ? ' - updating the page' : ''}');
      _rebuilds.add(RebuildReport(
        elapsed: sw.elapsed,
        ngxElapsed: ngx.elapsed,
        compileElapsed: compiled?.elapsed ?? Duration.zero,
        compileDetail: compiled?.detail ?? '',
        diagnostics: diagnostics,
        reloaded: reloaded,
        updated: updated,
        changedPaths: paths,
      ));
    } catch (e, st) {
      _compileDiagnostics = [Diagnostic(source: 'serve', severity: Severity.error, message: 'Rebuild failed: $e\n$st')];
      _printDiagnostics();
      _hub.broadcast('errors', {'buildId': buildId, 'diagnostics': [for (final d in diagnostics) d.toJson()]});
    } finally {
      _busy = null;
      gate.complete();
    }
  }

  /// Whether nothing but templates and styles changed since the last
  /// successful build, which is the one of the page (a failed build may have
  /// changed more).
  bool _onlyViews = true;

  /// The modules the page can replace to become the result of [compiled]
  /// (none when no code changed), or null when it has to be reloaded.
  ///
  /// The libraries ngx generates hold the views; the instances and the state
  /// of the application are of the classes in the other ones.
  List<String>? _hotModules(WebCompileResult? compiled) {
    final onlyViews = _onlyViews;
    _onlyViews = true;
    final modules = compiled?.changedModules;
    if (modules == null) return null;
    if (modules.isEmpty) return modules;
    return onlyViews ? compiled!.changedViews : null;
  }

  Future<void> _startSsr({required bool restart}) async {
    final s = ssr!;
    try {
      await (restart ? s.restart() : s.start());
      if (_ssrDiagnostics.isNotEmpty) {
        _ssrDiagnostics = const [];
        if (!hasErrors) _hub.broadcast('ok', {'buildId': buildId});
      }
    } on SsrStartException catch (e) {
      if (e.superseded) return;
      _ssrDiagnostics = e.diagnostics;
      _printDiagnostics();
      _hub.broadcast('errors', {'buildId': buildId, 'diagnostics': [for (final d in diagnostics) d.toJson()]});
    }
  }

  void _printDiagnostics() {
    for (final d in diagnostics) {
      (d.isError ? logger.error : logger.info)(d.format());
    }
  }

  static bool _isStylesheet(String path) =>
      path.endsWith('.css') || StyleLanguage.isPreprocessed(path);

  Future<void> get _idle => _busy?.future ?? Future<void>.value();

  // ---------------------------------------------------------------------------
  // HTTP

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final path = req.uri.path;
    if (path == devEventsPath) {
      await _hub.handle(req, initial: [
        ('hello', {'buildId': buildId, 'diagnostics': [for (final d in diagnostics) d.toJson()]}),
      ]);
      return;
    }
    if (path == devClientPath) {
      return _send(req, CompiledAsset.text(devClientScript, contentType: contentTypeFor('x.js'), etag: '"client-$_instance"'));
    }
    if (path == '/__ngx/status') {
      await _idle;
      res.headers.contentType = ContentType.json;
      res.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      res.write(jsonEncode({
        'buildId': buildId,
        'compiler': compiler.name,
        'diagnostics': [for (final d in diagnostics) d.toJson()],
      }));
      await res.close();
      return;
    }
    // Compiled output always wins over back ends and files in web/.
    final isRead = req.method == 'GET' || req.method == 'HEAD';
    if (path.startsWith('/__ngx/') || path.startsWith(compiler.entryUrlPath)) {
      await _idle;
      final asset = await compiler.asset(path);
      if (asset == null || !isRead) return _status(req, isRead ? HttpStatus.notFound : HttpStatus.methodNotAllowed);
      return _send(req, asset);
    }

    final proxy = this.proxy;
    if (proxy != null) {
      try {
        if (await proxy.handle(req, scheme: config.scheme)) return;
      } on IOException catch (e) {
        logger.error('ngx serve: proxy error for ${req.uri}: $e');
        try {
          return await _status(req, HttpStatus.badGateway);
        } on StateError {
          // The answer had started: cut it, so that it does not look complete.
          (await res.detachSocket(writeHeaders: false)).destroy();
          return;
        }
      }
    }

    // Each segment must name an entry inside web/ (no `..`, no backslash,
    // and on Windows no drive, stream or device name).
    if (req.uri.pathSegments.any((s) => s.isNotEmpty && (s.contains(r'\') || !isSafeRelativePath(s)))) {
      return _status(req, HttpStatus.badRequest);
    }

    // Sass and Less stylesheets, compiled (they win over generated CSS in web/).
    if (isRead) {
      final css = stylesheets.serve(path);
      if (css != null) return _send(req, css);
    }

    final file = _staticFile(path);
    final isHtmlFile = file != null && file.path.toLowerCase().endsWith('.html');
    if (file != null && !isHtmlFile && isRead) {
      return _send(req, CompiledAsset.fromFile(file)!);
    }

    final ssr = this.ssr;
    if (ssr != null && (!isRead || _acceptsHtml(req))) {
      await _idle;
      if (await _proxySsr(req, ssr)) return;
      if (!isRead) return _status(req, HttpStatus.badGateway);
    }
    if (!isRead) return _status(req, HttpStatus.methodNotAllowed);

    if (isHtmlFile) {
      await _idle;
      return _sendHtml(req, file);
    }
    // SPA fallback: client-side routes get index.html.
    final last = req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.last;
    if (_acceptsHtml(req) && !last.contains('.')) {
      final index = File(joinPath(config.webDir, 'index.html'));
      if (index.existsSync()) {
        await _idle;
        return _sendHtml(req, index);
      }
    }
    return _status(req, HttpStatus.notFound);
  }

  /// The file in web/ for URL [path] (`/` and directories map to index.html).
  File? _staticFile(String path) {
    var rel = Uri.decodeComponent(path);
    if (rel.endsWith('/')) rel = '${rel}index.html';
    // Segments were validated by _handle; concatenating (not joining)
    // keeps the result inside web/.
    final f = File(normalizePath('${config.webDir}/$rel'));
    final type = FileSystemEntity.typeSync(f.path);
    if (type == FileSystemEntityType.file) return f;
    if (type == FileSystemEntityType.directory) {
      final index = File(joinPath(f.path, 'index.html'));
      if (index.existsSync()) return index;
    }
    return null;
  }

  static bool _acceptsHtml(HttpRequest req) {
    final accept = req.headers.value(HttpHeaders.acceptHeader) ?? '';
    return accept.contains('text/html') || accept.contains('*/*');
  }

  Future<bool> _proxySsr(HttpRequest req, SsrProcess ssr) async {
    final Uri target;
    try {
      target = await ssr.ready;
    } on SsrStartException {
      return false; // Diagnostics are already reported; serve the CSR shell.
    } on StateError {
      return false;
    }
    try {
      await proxyRequest(_proxy ??= HttpClient(), req, target, scheme: config.scheme, transformHtml: (html) => injectDevClient(html, buildId));
      return true;
    } on SocketException catch (e) {
      _ssrDiagnostics = [Diagnostic(source: 'ssr', severity: Severity.error, message: 'The SSR server is not reachable: ${e.message}')];
      _printDiagnostics();
      return false;
    } on HttpException catch (e) {
      _ssrDiagnostics = [Diagnostic(source: 'ssr', severity: Severity.error, message: 'SSR proxy error: ${e.message}')];
      _printDiagnostics();
      return false;
    }
  }

  Future<void> _sendHtml(HttpRequest req, File file) async {
    final html = injectDevClient(await file.readAsString(), buildId);
    final bytes = utf8.encode(html);
    final res = req.response
      ..statusCode = HttpStatus.ok
      ..headers.set(HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..headers.contentLength = bytes.length;
    if (req.method != 'HEAD') res.add(bytes);
    await res.close();
  }

  Future<void> _send(HttpRequest req, CompiledAsset asset) async {
    final res = req.response;
    res.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-cache')
      ..set(HttpHeaders.etagHeader, asset.etag)
      ..set(HttpHeaders.contentTypeHeader, asset.contentType);
    final match = req.headers.value(HttpHeaders.ifNoneMatchHeader);
    if (match != null && match.split(',').map((s) => s.trim()).contains(asset.etag)) {
      res.statusCode = HttpStatus.notModified;
      await res.close();
      return;
    }
    final bytes = asset.bytes;
    if (bytes != null) {
      res.headers.contentLength = bytes.length;
      if (req.method != 'HEAD') res.add(bytes);
      await res.close();
      return;
    }
    final file = asset.file!;
    res.headers.contentLength = await file.length();
    if (req.method == 'HEAD') {
      await res.close();
    } else {
      await res.addStream(file.openRead());
      await res.close();
    }
  }

  Future<void> _status(HttpRequest req, int code) async {
    req.response
      ..statusCode = code
      ..headers.contentType = ContentType.text
      ..write('$code\n');
    await req.response.close();
  }

  /// Stops watching, closes browser connections, child processes and the
  /// HTTP server.
  Future<void> close() async {
    await _watcher?.close();
    await _hub.close();
    // Forcibly drop open connections (event streams, keep-alive sockets).
    await _http?.close(force: true);
    _proxy?.close(force: true);
    proxy?.close();
    await Future.wait<void>([
      if (ssr != null) ssr!.close(),
      compiler.dispose(),
      buildStep.dispose(),
    ]);
    await _rebuilds.close();
  }
}

/// What a build did (for the terminal, tests and benchmarks).
class RebuildReport {
  RebuildReport({
    required this.elapsed,
    required this.ngxElapsed,
    required this.compileElapsed,
    required this.compileDetail,
    required this.diagnostics,
    required this.reloaded,
    this.updated = false,
    this.initial = false,
    this.changedPaths = const {},
  });

  final Duration elapsed;
  final Duration ngxElapsed;
  final Duration compileElapsed;
  final String compileDetail;
  final List<Diagnostic> diagnostics;
  final bool reloaded;

  /// Whether the page was told to replace templates without reloading.
  final bool updated;
  final bool initial;
  final Set<String> changedPaths;
}
