import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/cli/serve/build_step.dart';
import 'package:ngx_next/src/cli/serve/client_script.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/diagnostics.dart';
import 'package:ngx_next/src/cli/serve/stylesheets.dart';
import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:test/test.dart';

import 'serve_test_utils.dart';

void main() {
  late Directory dir;
  late String root;
  late FakeBuildStep build;
  late FakeCompiler compiler;
  late DevServer server;
  late Uri url;

  /// Absolute path of [rel] in the project, spelled like the dev server and
  /// the file watcher spell it (platform separators).
  String p(String rel) => normalizePath('$root/$rel');

  Future<void> startServer({bool watch = false, StyleOptions? styles}) async {
    server = DevServer(
      config: ServeConfig(root: root, webDir: p('web'), entry: p('web/main.dart'), host: '127.0.0.1', port: 0),
      buildStep: build,
      compiler: compiler,
      logger: const ServeLogger(quiet: true),
      watch: watch,
      stylesheets: styles == null ? null : DevStylesheets(root: root, webDir: p('web'), options: styles),
    );
    url = await server.start();
  }

  setUp(() {
    dir = createTempProject();
    root = dir.path;
    build = FakeBuildStep();
    compiler = FakeCompiler();
  });

  tearDown(() async {
    await server.close();
    dir.deleteSync(recursive: true);
  });

  group('static serving', () {
    setUp(() => startServer());

    test('serves index.html for / with the dev client injected', () async {
      final r = await httpGet(url, headers: htmlAccept);
      expect(r.status, 200);
      expect(r.headers.contentType?.mimeType, 'text/html');
      expect(r.headers.value('x-frame-options'), isNull, reason: 'editors show the page in a frame');
      expect(r.body, contains('<app-root></app-root>'));
      expect(r.body, contains('<script src="$devClientPath?b=${Uri.encodeQueryComponent(server.buildId)}" async></script></head>'));
      expect(build.calls, [null], reason: 'initial full ngx build');
      expect(compiler.generation, 1);
    });

    test('serves files with content type, ETag and 304', () async {
      final css = await httpGet(url.replace(path: '/styles.css'));
      expect(css.status, 200);
      expect(css.headers.value('content-type'), 'text/css; charset=utf-8');
      expect(css.body, 'body { color: red; }\n');
      final etag = css.headers.value('etag')!;
      final again = await httpGet(url.replace(path: '/styles.css'), headers: {'if-none-match': etag});
      expect(again.status, 304);
      expect((await httpGet(url.replace(path: '/favicon.svg'))).headers.value('content-type'), 'image/svg+xml');
      expect((await httpGet(url.replace(path: '/assets/data.json'))).body, '{"a": 1}\n');
    });

    test('HEAD has headers and no body', () async {
      final r = await httpGet(url.replace(path: '/styles.css'), method: 'HEAD');
      expect(r.status, 200);
      expect(r.headers.contentLength, 'body { color: red; }\n'.length);
      expect(r.body, isEmpty);
    });

    test('compiled output comes from the compiler and wins over web/', () async {
      File(p('web/main.dart.js')).writeAsStringSync('stale dart2js output');
      final r = await httpGet(url.replace(path: '/main.dart.js'));
      expect(r.status, 200);
      expect(r.body, 'console.log("generation 1");');
      expect(r.headers.value('content-type'), startsWith('text/javascript'));
    });

    test('serves the dev client script and status', () async {
      final js = await httpGet(url.replace(path: devClientPath));
      expect(js.status, 200);
      expect(js.body, contains("new EventSource('/__ngx/events')"));
      expect(js.body, contains('__ngx_error_overlay'));
      final status = jsonDecode((await httpGet(url.replace(path: '/__ngx/status'))).body) as Map;
      expect(status['buildId'], server.buildId);
      expect(status['compiler'], 'fake');
      expect(status['diagnostics'], isEmpty);
    });

    test('rejects path traversal', () async {
      final r = await httpGet(url.replace(path: '/assets/%2E%2E/%2E%2E/lib/a.dart'));
      expect(r.status, anyOf(400, 404));
      expect(r.body, isNot(contains('int a()')));
    });
  });

  group('SPA fallback', () {
    setUp(() => startServer());

    test('unknown routes that accept HTML get index.html', () async {
      for (final path in ['/todos', '/todos/42/edit', '/deep/link/']) {
        final r = await httpGet(url.replace(path: path), headers: htmlAccept);
        expect(r.status, 200, reason: path);
        expect(r.body, contains('<app-root></app-root>'), reason: path);
        expect(r.body, contains(devClientPath), reason: path);
      }
    });

    test('missing files and non-HTML requests are 404', () async {
      expect((await httpGet(url.replace(path: '/missing.js'), headers: htmlAccept)).status, 404);
      expect((await httpGet(url.replace(path: '/todos'), headers: {'accept': 'application/json'})).status, 404);
      expect((await httpGet(url.replace(path: '/missing.png'))).status, 404);
    });

    test('non-GET requests are rejected without SSR', () async {
      expect((await httpGet(url.replace(path: '/todos'), method: 'POST')).status, 405);
    });
  });

  group('live reload', () {
    test('a source change runs ngx build, recompiles and sends reload (real watcher)', () async {
      await startServer(watch: true);
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      final hello = await sse.next('hello');
      expect((hello.json as Map)['buildId'], server.buildId);
      final source = p('lib/a.dart');
      final generated = p('lib/a.ngx.dart');
      build.onBuild = (changed) =>
          BuildStepResult(changedOutputs: changed != null && changed.contains(source) ? {generated} : const {});
      // Give the OS watcher a moment to start. (FSEvents may still report
      // the files the test just created; those batches are harmless.)
      await Future<void>.delayed(const Duration(milliseconds: 300));
      File(source).writeAsStringSync('int a() => 2;\n');

      await eventually(() => compiler.recompiles.any((s) => s.contains(generated)));
      // Every change builds incrementally (the batch may also hold files the
      // test created, which FSEvents can report late).
      expect(build.calls.skip(1), everyElement(isNotNull));
      expect(compiler.recompiles.lastWhere((s) => s.contains(generated)), containsAll([source, generated]));
      final reload = await sse.next('reload');
      expect((reload.json as Map)['buildId'], isNotNull);
      final js = await httpGet(url.replace(path: '/main.dart.js'));
      expect(js.body, contains('generation ${compiler.generation}'));
      expect(compiler.generation, greaterThan(1));
    });

    test('a template change triggers an incremental ngx build', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      build.next = BuildStepResult(changedOutputs: {p('lib/a.ngx.dart')});
      await server.onChanges({p('lib/a.html')});
      await sse.next('reload');
      expect(build.calls.last, {p('lib/a.html')});
      expect(compiler.recompiles.last, {p('lib/a.ngx.dart')});
    });

    test('CSS in web/ is hot-swapped without a reload or recompile', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      await server.onChanges({p('web/styles.css')});
      final css = await sse.next('css');
      expect((css.json as Map)['path'], '/styles.css');
      expect((css.json as Map)['version'], 1);
      // ngx build still runs (a component could use the file), but nothing
      // was regenerated, so there is no recompile and no reload.
      expect(build.calls.last, {p('web/styles.css')});
      expect(compiler.recompiles, isEmpty);
      expect(sse.events.where((e) => e.name == 'reload'), isEmpty);
      await server.onChanges({p('web/nested/theme.css')});
      expect(((await sse.next('css')).json as Map)['path'], '/nested/theme.css');
    });

    group('hot module replacement', () {
      late SseListener sse;

      setUp(() async {
        await startServer();
        sse = await SseListener.connect(url);
        addTearDown(sse.close);
        await sse.next('hello');
      });

      /// Rebuilds after a change of `lib/a.dart`.
      Future<void> change({required bool onlyViews, required List<String>? modules}) {
        build.next = BuildStepResult(changedOutputs: {p('lib/a.ngx.dart')}, onlyViewsChanged: onlyViews);
        compiler.changedModules = modules;
        return server.onChanges({p('lib/a.dart')});
      }

      List<String> sent() => [for (final e in sse.events.skip(1)) e.name];

      test('changed views update the page without reloading it', () async {
        final before = server.buildId;
        await change(onlyViews: true, modules: ['/m/a.ngx.js']);
        final hot = (await sse.next('hot')).json as Map;
        expect(hot['modules'], ['/m/a.ngx.js']);
        expect(hot['buildId'], server.buildId);
        expect(server.buildId, isNot(before));
        await change(onlyViews: true, modules: ['/m/a.ngx.js', '/m/b.ngx.js']);
        expect(((await sse.next('hot')).json as Map)['version'], isNot(hot['version']));
        expect(sent(), ['hot', 'hot']);
      });

      test('any other change reloads the page', () async {
        await change(onlyViews: false, modules: ['/m/a.ngx.js']);
        await sse.next('reload');
        // A library that ngx does not generate, or shares a module with one.
        await change(onlyViews: true, modules: ['/m/a.js', '/m/a.ngx.js']);
        await sse.next('reload');
        // The compiler does not tell.
        await change(onlyViews: true, modules: null);
        await sse.next('reload');
        // A file of web/ in the same batch.
        build.next = BuildStepResult(changedOutputs: {p('lib/a.ngx.dart')}, onlyViewsChanged: true);
        compiler.changedModules = ['/m/a.ngx.js'];
        await server.onChanges({p('lib/a.dart'), p('web/favicon.svg')});
        await sse.next('reload');
        expect(sent(), ['reload', 'reload', 'reload', 'reload']);
      });

      test('a change of no code does nothing', () async {
        final before = server.buildId;
        await change(onlyViews: false, modules: const []);
        await change(onlyViews: true, modules: ['/m/a.ngx.js']);
        await sse.next('hot');
        expect(sent(), ['hot']);
        expect(server.buildId, isNot(before));
      });

      test('what changed in failed builds counts', () async {
        Diagnostic error() => Diagnostic(source: 'fake', severity: Severity.error, message: 'no');
        compiler.nextDiagnostics = [error()];
        await change(onlyViews: false, modules: null);
        await sse.next('errors');
        await change(onlyViews: true, modules: ['/m/a.ngx.js']);
        await sse.next('reload');

        compiler.nextDiagnostics = [error()];
        await change(onlyViews: true, modules: null);
        await sse.next('errors');
        await change(onlyViews: true, modules: ['/m/a.ngx.js']);
        await sse.next('hot');

        // Back to the code of the page: only the errors go away.
        compiler.nextDiagnostics = [error()];
        await change(onlyViews: false, modules: null);
        await sse.next('errors');
        await change(onlyViews: false, modules: const []);
        await sse.next('ok');
      });
    });

    test('other web/ files reload without recompiling', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      await server.onChanges({p('web/favicon.svg')});
      await sse.next('reload');
      expect(compiler.recompiles, isEmpty);
    });

    test('requests for compiled output wait for the running build', () async {
      await startServer();
      compiler.hold = Completer<void>();
      final rebuild = server.onChanges({p('lib/a.dart')});
      await eventually(() => compiler.recompiles.isNotEmpty);
      var answered = false;
      final js = httpGet(url.replace(path: '/main.dart.js')).then((r) {
        answered = true;
        return r;
      });
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(answered, isFalse);
      compiler.hold!.complete();
      expect((await js).body, contains('generation 2'));
      await rebuild;
    });

    test('changes during a build are batched into one more build', () async {
      await startServer();
      compiler.hold = Completer<void>();
      final first = server.onChanges({p('lib/a.dart')});
      await eventually(() => compiler.recompiles.length == 1);
      unawaited(server.onChanges({p('lib/b.dart')}));
      unawaited(server.onChanges({p('lib/c.dart')}));
      compiler.hold!.complete();
      await first;
      expect(compiler.recompiles, [
        {p('lib/a.dart')},
        {p('lib/b.dart'), p('lib/c.dart')},
      ]);
    });
  });

  group('error overlay', () {
    test('compile errors are sent with file:line and cleared by a fix', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      final buildBefore = server.buildId;

      compiler.nextDiagnostics = parseCfeDiagnostics(
        "lib/a.dart:1:12: Error: Expected ';' after this.\nint a() => 2\n           ^\n",
        source: 'ddc',
      );
      await server.onChanges({p('lib/a.dart')});
      final errors = await sse.next('errors');
      final list = (errors.json as Map)['diagnostics'] as List;
      expect(list, hasLength(1));
      final d = list.single as Map;
      expect(d['file'], 'lib/a.dart');
      expect(d['line'], 1);
      expect(d['column'], 12);
      expect(d['location'], 'lib/a.dart:1:12');
      expect(d['severity'], 'error');
      expect(d['source'], 'ddc');
      expect(d['message'], "Expected ';' after this.");
      expect(d['context'], contains('int a() => 2'));
      expect(server.buildId, buildBefore, reason: 'no reload on errors');

      // A browser connecting now gets the errors right away.
      final late = await SseListener.connect(url);
      addTearDown(late.close);
      final hello = await late.next('hello');
      expect(((hello.json as Map)['diagnostics'] as List).single, containsPair('line', 1));
      final status = jsonDecode((await httpGet(url.replace(path: '/__ngx/status'))).body) as Map;
      expect((status['diagnostics'] as List).single, containsPair('location', 'lib/a.dart:1:12'));

      await server.onChanges({p('lib/a.dart')});
      await sse.next('reload');
      expect(server.diagnostics, isEmpty);
    });

    test('ngx build errors are reported (and still compiled)', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      build.next = BuildStepResult(
        diagnostics: parseNgxOutput("$root/lib/a.dart:3:5: error NG8001: 'foo-bar' is not a known element", root: root),
      );
      await server.onChanges({p('lib/a.dart')});
      final d = (((await sse.next('errors')).json as Map)['diagnostics'] as List).single as Map;
      expect(d['source'], 'ngx');
      expect(d['code'], 'NG8001');
      expect(d['location'], 'lib/a.dart:3:5');
      expect(compiler.recompiles, hasLength(1));
    });

    test('warnings alone do not block the reload', () async {
      await startServer();
      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      build.next = BuildStepResult(diagnostics: [
        Diagnostic(source: 'ngx', severity: Severity.warning, message: 'unused', file: 'lib/a.dart', line: 1),
      ]);
      await server.onChanges({p('lib/a.dart')});
      await sse.next('reload');
    });
  });

  test('close() disposes the build step and the compiler and ends event streams', () async {
    await startServer();
    final sse = await SseListener.connect(url);
    await sse.next('hello');
    expect(server.connectedClients, 1);
    await server.close();
    expect(build.disposed, isTrue);
    expect(compiler.disposed, isTrue);
    await sse.close();
    // tearDown closes again: must be harmless.
  });

  group('Sass stylesheets', () {
    void write(String rel, String content) => File(p(rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);

    test('web/*.scss is served as CSS at the .css URL and hot-swapped when a partial changes', () async {
      write('web/_vars.scss', r'$c: red;');
      write('web/theme.scss', "@use 'vars';\nbody { color: vars.\$c; }\n");
      // A stale CSS file generated by `ngx build` does not shadow the source.
      write('web/theme.css', '/* GENERATED CODE - DO NOT MODIFY BY HAND. Compiled by ngx from theme.scss. */\nold\n');
      await startServer();
      final css = await httpGet(url.replace(path: '/theme.css'));
      expect(css.status, 200);
      expect(css.headers.value('content-type'), 'text/css; charset=utf-8');
      expect(css.body, 'body {\n  color: red;\n}');
      expect((await httpGet(url.replace(path: '/_vars.css'))).status, 404, reason: 'partials are not served');

      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      write('web/_vars.scss', r'$c: blue;');
      await server.onChanges({p('web/_vars.scss')});
      expect(((await sse.next('css')).json as Map)['path'], '/theme.css');
      expect(sse.events.where((e) => e.name == 'reload'), isEmpty);
      expect((await httpGet(url.replace(path: '/theme.css'))).body, 'body {\n  color: blue;\n}');
    });

    test('files referenced by url() are served', () async {
      write('web/css/theme.scss', "body { background: url('../../lib/bg.png'); }\n");
      write('lib/bg.png', 'png');
      await startServer();
      final css = await httpGet(url.replace(path: '/css/theme.css'));
      expect(css.body, contains('url("../media/bg-PVIPRHR2.png")'));
      final image = await httpGet(url.replace(path: '/media/bg-PVIPRHR2.png'));
      expect((image.status, image.headers.value('content-type'), image.body), (200, 'image/png', 'png'));
      expect((await httpGet(url.replace(path: '/media/bg.png'))).status, 404);

      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      write('lib/bg.png', 'woff2');
      build.calls.clear();
      await server.onChanges({p('lib/bg.png')});
      expect(((await sse.next('css')).json as Map)['path'], '/css/theme.css');
      expect((await httpGet(url.replace(path: '/css/theme.css'))).body, contains('bg-3KIEXZKG.png'));
      expect(build.calls.single, {p('lib/bg.png')}, reason: 'components can reference it');

      // The copies made by the build are not changes.
      build.calls.clear();
      await server.onChanges({p('web/media/bg-3KIEXZKG.png')});
      expect(build.calls, isEmpty);
      expect(sse.events.where((e) => e.name == 'reload'), isEmpty);
    });

    test('Sass errors are reported with their location', () async {
      write('web/theme.scss', 'body {\n  color: \$missing;\n}\n');
      await startServer();
      final error = server.diagnostics.singleWhere((d) => d.source == 'sass');
      expect(error.isError, isTrue);
      expect(error.message, 'Undefined variable.');
      expect((error.file, error.line, error.column), ('web/theme.scss', 2, 10));
      write('web/theme.scss', 'body { color: red; }\n');
      await server.onChanges({p('web/theme.scss')});
      expect(server.diagnostics.where((d) => d.source == 'sass'), isEmpty);
    });

    test('web/*.less is served, hot-swapped when an import changes, and its errors are reported', () async {
      write('web/_vars.less', '@c: red;');
      write('web/theme.less', "@import '_vars';\nbody { color: @c; }\n");
      write('web/cmp.less', '.cmp { .n { a: b } }\n');
      await startServer(styles: StyleOptions(sassPath: '', sourceMap: true));
      final css = await httpGet(url.replace(path: '/theme.css'));
      expect(css.headers.value('content-type'), 'text/css; charset=utf-8');
      expect(css.body, '/* web/theme.less */\nbody {\n  color: red;\n}\n/*# sourceMappingURL=theme.css.map */\n');
      final map = await httpGet(url.replace(path: '/theme.css.map'));
      expect((jsonDecode(map.body) as Map)['sources'], ['web/theme.less']);
      expect((await httpGet(url.replace(path: '/_vars.css'))).status, 404);
      expect((await httpGet(url.replace(path: '/cmp.less'))).body, contains('.cmp .n {'));
      expect((await httpGet(url.replace(path: '/cmp.less.map'))).status, 200);

      final sse = await SseListener.connect(url);
      addTearDown(sse.close);
      await sse.next('hello');
      write('web/_vars.less', '@c: blue;');
      await server.onChanges({p('web/_vars.less')});
      expect(((await sse.next('css')).json as Map)['path'], '/theme.css');
      expect((await httpGet(url.replace(path: '/theme.css'))).body, contains('color: blue;'));

      write('web/_vars.less', '\n@d: blue;');
      await server.onChanges({p('web/_vars.less')});
      final error = server.diagnostics.singleWhere((d) => d.source == 'less');
      expect(error.message, 'variable @c is undefined');
      expect((error.file, error.line, error.column), ('web/theme.less', 2, 15));
    });

    test('linked .scss stylesheets and the sass_builder .css rule', () async {
      write('web/cmp.scss', '.cmp { a: b; }\n');
      write('web/sub/legacy.sass', '.legacy\n  c: d\n');
      await startServer();
      expect((await httpGet(url.replace(path: '/cmp.scss'))).body, '.cmp {\n  a: b;\n}');
      expect((await httpGet(url.replace(path: '/sub/legacy.css'))).body, '.legacy {\n  c: d;\n}');
      // A real CSS file wins.
      expect((await httpGet(url.replace(path: '/styles.css'))).body, 'body { color: red; }\n');
    });

    test('source maps (development): /x.css links /x.css.map, which is served', () async {
      write('web/_vars.scss', r'$c: red;');
      write('web/theme.scss', "@use 'vars';\nbody { color: vars.\$c; }\n");
      write('web/cmp.scss', '.cmp { a: b; }\n');
      await startServer(styles: StyleOptions(sassPath: '', sourceMap: true));
      final css = await httpGet(url.replace(path: '/theme.css'));
      expect(css.body, '/* web/theme.scss */\nbody {\n  color: red;\n}\n/*# sourceMappingURL=theme.css.map */\n');
      final map = await httpGet(url.replace(path: '/theme.css.map'));
      expect(map.status, 200);
      expect(map.headers.value('content-type'), 'application/json; charset=utf-8');
      final json = jsonDecode(map.body) as Map<String, Object?>;
      expect(json['sources'], ['web/theme.scss', 'web/_vars.scss']);
      expect(json['sourcesContent'], ["@use 'vars';\nbody { color: vars.\$c; }\n", r'$c: red;']);
      // A component stylesheet linked by URL (external runtime styles); its
      // map requested before it.
      final cmpMap = await httpGet(url.replace(path: '/cmp.scss.map'));
      expect(cmpMap.status, 200);
      expect((jsonDecode(cmpMap.body) as Map)['sources'], ['web/cmp.scss']);
      expect((await httpGet(url.replace(path: '/cmp.scss'))).body, endsWith('/*# sourceMappingURL=cmp.scss.map */\n'));
      expect((await httpGet(url.replace(path: '/missing.css.map'))).status, 404);

      // An edit updates both.
      write('web/_vars.scss', r'$c: blue;');
      await server.onChanges({p('web/_vars.scss')});
      expect((await httpGet(url.replace(path: '/theme.css'))).body, contains('color: blue;'));
      expect((await httpGet(url.replace(path: '/theme.css.map'))).body, contains(r'$c: blue;'));
    });

    test('hidden source maps are served without the sourceMappingURL comment; minified', () async {
      write('web/theme.scss', 'body { color: #ff0000; }\n');
      await startServer(styles: StyleOptions(sassPath: '', sourceMap: true, sourceMapHidden: true, minify: true));
      expect((await httpGet(url.replace(path: '/theme.css'))).body, 'body{color:red}\n');
      expect((await httpGet(url.replace(path: '/theme.css.map'))).status, 200);
    });
  });
}
