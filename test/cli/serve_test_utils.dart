// Fakes and helpers for the `ngx serve` tests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/cli/serve/build_step.dart';
import 'package:ngx_next/src/cli/serve/diagnostics.dart';
import 'package:ngx_next/src/cli/serve/sse.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';

/// Records build calls; returns [next] (then resets it to a clean result).
class FakeBuildStep implements NgxBuildStep {
  final List<Set<String>?> calls = [];
  BuildStepResult next = BuildStepResult();
  bool disposed = false;

  /// When set, computes the result instead of [next].
  BuildStepResult Function(Set<String>? changedPaths)? onBuild;

  @override
  Future<BuildStepResult> build({Set<String>? changedPaths}) async {
    calls.add(changedPaths);
    final f = onBuild;
    if (f != null) return f(changedPaths);
    final r = next;
    next = BuildStepResult();
    return r;
  }

  @override
  Future<void> dispose() async => disposed = true;
}

/// Serves `/main.dart.js` with the compile generation in it.
class FakeCompiler implements WebCompiler {
  final List<Set<String>> recompiles = [];
  int generation = 0;
  List<Diagnostic> nextDiagnostics = const [];

  /// `WebCompileResult.changedModules` of the successful recompilations.
  List<String>? changedModules;
  bool disposed = false;

  /// Completes compilations only when set and completed by the test.
  Completer<void>? hold;

  @override
  String get name => 'fake';

  @override
  String get entryUrlPath => '/main.dart.js';

  @override
  Future<WebCompileResult> start() async {
    generation++;
    return WebCompileResult(success: true, detail: 'fake');
  }

  @override
  Future<WebCompileResult> recompile(Set<String> changedFiles) async {
    recompiles.add(changedFiles);
    final h = hold;
    if (h != null) await h.future;
    final d = nextDiagnostics;
    nextDiagnostics = const [];
    final ok = !d.any((x) => x.isError);
    if (ok) generation++;
    return WebCompileResult(success: ok, diagnostics: d, detail: 'fake', changedModules: ok ? changedModules : null);
  }

  @override
  Future<CompiledAsset?> asset(String path) async {
    if (path != entryUrlPath) return null;
    return CompiledAsset.bytes(Uint8List.fromList(utf8.encode('console.log("generation $generation");')),
        contentType: 'text/javascript; charset=utf-8', etag: '"fake-$generation"');
  }

  @override
  Future<void> dispose() async => disposed = true;
}

class Response {
  Response(this.status, this.headers, this.body);
  final int status;
  final HttpHeaders headers;
  final String body;
}

final HttpClient _client = HttpClient();

Future<Response> httpGet(Uri url, {Map<String, String> headers = const {}, String method = 'GET'}) async {
  final req = await _client.openUrl(method, url);
  headers.forEach(req.headers.set);
  final res = await req.close();
  final body = await utf8.decodeStream(res);
  return Response(res.statusCode, res.headers, body);
}

const Map<String, String> htmlAccept = {'accept': 'text/html,application/xhtml+xml,*/*;q=0.8'};

/// An open `/__ngx/events` stream.
class SseListener {
  SseListener._(this._request, this._sub);

  static Future<SseListener> connect(Uri base) async {
    final client = HttpClient();
    final req = await client.getUrl(base.replace(path: '/__ngx/events'));
    final res = await req.close();
    late SseListener l;
    final sub = parseSse(res).listen((e) => l._add(e));
    l = SseListener._(client, sub);
    return l;
  }

  final HttpClient _request;
  final StreamSubscription<SseEvent> _sub;
  final List<SseEvent> events = [];
  final List<(String, Completer<SseEvent>)> _waiters = [];
  int _cursor = 0;

  void _add(SseEvent e) {
    events.add(e);
    _deliver();
  }

  void _deliver() {
    while (_waiters.isNotEmpty) {
      final (name, c) = _waiters.first;
      var found = false;
      while (_cursor < events.length) {
        final e = events[_cursor++];
        if (e.name == name) {
          _waiters.removeAt(0);
          c.complete(e);
          found = true;
          break;
        }
      }
      if (!found) return;
    }
  }

  /// The next event named [name] after the last one returned.
  Future<SseEvent> next(String name, {Duration timeout = const Duration(seconds: 15)}) {
    final c = Completer<SseEvent>();
    _waiters.add((name, c));
    _deliver();
    return c.future.timeout(timeout, onTimeout: () => throw TimeoutException('No "$name" event; got $events'));
  }

  Future<void> close() async {
    await _sub.cancel();
    _request.close(force: true);
  }
}

/// A temp package with web/index.html, web/styles.css, lib/a.dart.
Directory createTempProject() {
  final dir = Directory(Directory.systemTemp.createTempSync('ngx_serve_test').resolveSymbolicLinksSync());
  void write(String path, String content) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  write('web/index.html', '<!DOCTYPE html>\n<html><head><title>t</title><link rel="stylesheet" href="styles.css">'
      '<script defer src="main.dart.js"></script></head><body><app-root></app-root></body></html>\n');
  write('web/styles.css', 'body { color: red; }\n');
  write('web/favicon.svg', '<svg xmlns="http://www.w3.org/2000/svg"/>\n');
  write('web/assets/data.json', '{"a": 1}\n');
  write('lib/a.dart', 'int a() => 1;\n');
  return dir;
}

/// Polls [condition] until true.
Future<void> eventually(bool Function() condition, {Duration timeout = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('Condition not met in $timeout');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
