// Dev-mode SSR: the app's server entrypoint (e.g. bin/server.dart) runs in
// a child Dart VM and is restarted after each successful rebuild; page
// requests are proxied to it.
//
// A child process rather than `Isolate.spawnUri`: user server code may call
// exit(), block the event loop, leak memory or leave sockets open, and none
// of that can take the dev server down or accumulate across restarts; a
// fresh VM also always sees the latest code, with none of the state of the
// previous one. With an [SsrCompiler] it loads the compiled program, which
// takes about 50 ms; compiling it from source takes about a second.
//
// Contract for the entrypoint: listen for HTTP on the `PORT` environment
// variable (and `HOST`, default 127.0.0.1). `NGX_DEV=true` is set.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'diagnostics.dart';
import 'processes.dart';
import 'ssr_compiler.dart';

class SsrStartException implements Exception {
  SsrStartException(this.message, this.output, {this.superseded = false, this.root});
  final String message;

  /// Package root: paths under it are reported relative to it.
  final String? root;

  /// The start was abandoned because a newer restart began.
  final bool superseded;

  /// The child's recent output (compile errors, stack traces).
  final String output;

  List<Diagnostic> get diagnostics {
    final parsed = parseCfeDiagnostics(output, source: 'ssr', root: root);
    if (parsed.any((d) => d.isError)) return parsed;
    return [Diagnostic(source: 'ssr', severity: Severity.error, message: '$message\n$output'.trim())];
  }

  @override
  String toString() => 'SsrStartException: $message';
}

class SsrProcess {
  SsrProcess({
    required this.entry,
    required this.root,
    required this.dartExecutable,
    this.packagesFile,
    this.compiler,
    this.host = '127.0.0.1',
    this.startTimeout = const Duration(seconds: 60),
    this.vmArgs = const ['--enable-asserts'],
    this.environment = const {},
    this.onOutput,
  });

  /// Absolute path of the server entrypoint.
  final String entry;
  final String root;
  final String dartExecutable;
  final String? packagesFile;

  /// Compiles the program; without it the child runs [entry] from source.
  final SsrCompiler? compiler;
  final String host;
  final Duration startTimeout;
  final List<String> vmArgs;

  /// More environment variables of the child.
  final Map<String, String> environment;

  /// Receives every line the child prints (defaults to the terminal).
  final void Function(String line, {required bool isError})? onOutput;

  Process? _process;
  Future<Uri>? _ready;
  final List<String> _tail = [];
  int _generation = 0;
  bool _stopped = false;

  /// pid of the running child process, if any. On Windows this is the
  /// `dart` launcher, which runs the program in a child VM process (the
  /// program's own `pid` differs); [stop] terminates both.
  int? get pid => _process?.pid;

  /// The running child's exit code future (for tests).
  Future<int>? get exitCode => _process?.exitCode;

  /// Completes with the child's base URL once it accepts connections; fails
  /// with [SsrStartException] if it exits or times out first.
  Future<Uri> get ready => _ready ?? (throw StateError('SsrProcess not started'));

  bool get isRunning => _process != null;

  Future<Uri> start() => _launch(Future<void>.value());

  /// Stops the running child (if any) and starts a new one. [ready] refers
  /// to the new child right away.
  Future<Uri> restart() => _launch(stop());

  Future<Uri> _launch(Future<void> before) {
    final f = before.then((_) {
      _stopped = false;
      return _start(++_generation);
    });
    _ready = f;
    // Callers that never await it must not see an unhandled error.
    f.ignore();
    return f;
  }

  Future<Uri> _start(int gen) async {
    _tail.clear();
    final compiled = await compiler?.compile();
    if (gen != _generation) throw SsrStartException('Superseded by a restart.', '', superseded: true);
    if (compiled != null) {
      if (!compiled.success) {
        throw SsrStartException('The SSR server does not compile.', compiled.output, root: root);
      }
      if (compiled.output.isNotEmpty) {
        for (final line in const LineSplitter().convert(compiled.output)) {
          _emit(line, isError: true);
        }
      }
    }
    final port = await _freePort(host);
    final p = await Process.start(
      dartExecutable,
      [...vmArgs, if (packagesFile != null) '--packages=$packagesFile', compiled?.program ?? entry],
      workingDirectory: root,
      environment: {...environment, 'PORT': '$port', 'HOST': host, 'NGX_DEV': 'true'},
    );
    if (gen != _generation) {
      // A stop/restart happened while this child was being spawned.
      await killProcessTree(p, signal: ProcessSignal.sigkill);
      throw SsrStartException('Superseded by a restart.', '', superseded: true);
    }
    _process = p;
    var exited = false;
    int? code;
    p.exitCode.then((c) {
      exited = true;
      code = c;
      if (identical(_process, p)) _process = null;
      if (!_stopped && gen == _generation) _emit('[ssr] server exited with code $c', isError: true);
    });
    _pipe(p.stdout, isError: false);
    _pipe(p.stderr, isError: true);

    final url = Uri(scheme: 'http', host: host, port: port);
    final deadline = DateTime.now().add(startTimeout);
    var delay = const Duration(milliseconds: 20);
    while (true) {
      if (exited) {
        // Let the output pipes drain so compile errors are complete.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw SsrStartException('The SSR server exited with code $code before listening on port $port.', _tail.join('\n'),
            root: root);
      }
      if (gen != _generation) {
        if (!exited) await killProcessTree(p, signal: ProcessSignal.sigkill);
        throw SsrStartException('Superseded by a restart.', '', superseded: true);
      }
      try {
        final s = await Socket.connect(host, port, timeout: const Duration(milliseconds: 500));
        s.destroy();
        return url;
      } on SocketException {
        if (DateTime.now().isAfter(deadline)) {
          throw SsrStartException('The SSR server did not listen on $host:$port within ${startTimeout.inSeconds}s '
              '(it must listen on the PORT environment variable).', _tail.join('\n'), root: root);
        }
        await Future<void>.delayed(delay);
        if (delay < const Duration(milliseconds: 100)) delay *= 2;
      }
    }
  }

  void _pipe(Stream<List<int>> s, {required bool isError}) {
    s.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      _tail.add(line);
      if (_tail.length > 200) _tail.removeAt(0);
      _emit(line, isError: isError);
    });
  }

  void _emit(String line, {required bool isError}) {
    final out = onOutput;
    if (out != null) {
      out(line, isError: isError);
    } else {
      (isError ? stderr : stdout).writeln(line.startsWith('[ssr]') ? line : '[ssr] $line');
    }
  }

  /// SIGTERM, then SIGKILL after [grace] (POSIX); on Windows the child and
  /// the VM it launched are terminated right away (see [stopProcess]).
  Future<void> stop({Duration grace = const Duration(seconds: 2)}) async {
    _stopped = true;
    _generation++;
    final p = _process;
    _process = null;
    if (p == null) return;
    await stopProcess(p, grace: grace);
  }

  /// [stop], and stops the compiler.
  Future<void> close() => Future.wait<void>([stop(), if (compiler case final c?) c.close()]);

  static Future<int> _freePort(String host) async {
    final s = await ServerSocket.bind(host, 0);
    final port = s.port;
    await s.close();
    return port;
  }
}

const Set<String> _hopByHop = {
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
  'host',
  'content-length',
  'accept-encoding',
  'content-encoding',
};

/// Forwards [request] to [target] (scheme/host/port) and writes the answer.
/// HTML answers go through [transformHtml] (dev client injection).
Future<void> proxyRequest(HttpClient client, HttpRequest request, Uri target,
    {String scheme = 'http', String Function(String html)? transformHtml}) async {
  final uri = target.replace(path: request.uri.path, query: request.uri.hasQuery ? request.uri.query : null);
  final out = await client.openUrl(request.method, uri);
  out.followRedirects = false;
  request.headers.forEach((name, values) {
    if (_hopByHop.contains(name)) return;
    for (final v in values) {
      out.headers.add(name, v, preserveHeaderCase: true);
    }
  });
  final host = request.headers.host;
  if (host != null) out.headers.set('x-forwarded-host', request.headers.value(HttpHeaders.hostHeader) ?? host);
  out.headers.set('x-forwarded-proto', scheme);
  await out.addStream(request);
  final res = await out.close();

  final r = request.response;
  r.statusCode = res.statusCode;
  r.reasonPhrase = res.reasonPhrase;
  res.headers.forEach((name, values) {
    if (_hopByHop.contains(name)) return;
    for (final v in values) {
      r.headers.add(name, v, preserveHeaderCase: true);
    }
  });
  final isHtml = res.headers.contentType?.mimeType == 'text/html';
  if (isHtml && transformHtml != null && request.method != 'HEAD') {
    final body = await utf8.decodeStream(res);
    final bytes = utf8.encode(transformHtml(body));
    r.headers.contentLength = bytes.length;
    r.add(bytes);
    await r.close();
  } else {
    await r.addStream(res);
    await r.close();
  }
}
