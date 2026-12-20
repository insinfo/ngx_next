// `ngx serve --proxy-config`: forwards matching requests to back ends, with
// the configuration format of `ng serve` (Vite's `server.proxy`, webpack's
// array form with `context`, globs and `pathRewrite`):
//
//   {
//     // Comments and trailing commas are allowed.
//     "/api": {
//       "target": "http://localhost:3000",
//       "changeOrigin": true,
//       "pathRewrite": {"^/api": ""}
//     },
//     "/live/**": {"target": "ws://localhost:3000", "ws": true}
//   }
//
// A key starting with `^` is a regular expression tested against the URL
// (path and query); a key with glob characters is a glob matched against the
// path; any other key is a prefix of the URL. The first matching key wins.
//
// JavaScript configuration files, and the options that are functions there
// (`bypass`, `configure`, `rewrite`), have no equivalent.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../paths.dart';

/// The options of one proxied context (names as in Vite and http-proxy).
class ProxyRule {
  ProxyRule._(this.context, this._matches,
      {required this.target,
      this.changeOrigin = false,
      this.secure = true,
      this.ws = false,
      this.xfwd = false,
      this.ignorePath = false,
      this.prependPath = true,
      this.autoRewrite = false,
      this.hostRewrite,
      this.protocolRewrite,
      this.auth,
      this.headers = const {},
      this.pathRewrite = const [],
      this.cookieDomainRewrite,
      this.cookiePathRewrite,
      this.proxyTimeout});

  /// The key of the rule in the configuration.
  final String context;
  final bool Function(Uri url, String urlText) _matches;

  final Uri target;

  /// Sends the target's host in the `Host` header.
  final bool changeOrigin;

  /// Verifies the TLS certificate of the target.
  final bool secure;

  /// Forwards WebSocket upgrades too (implied by a `ws:`/`wss:` target).
  final bool ws;

  /// Adds the `x-forwarded-*` headers.
  final bool xfwd;

  /// Requests the target's own path, ignoring the one of the request.
  final bool ignorePath;

  /// Prepends the target's path to the one of the request.
  final bool prependPath;

  /// Rewrites the host of redirects to the one of the request.
  final bool autoRewrite;
  final String? hostRewrite;
  final String? protocolRewrite;

  /// `user:password` for the `Authorization` header.
  final String? auth;

  /// Headers added to the request.
  final Map<String, String> headers;

  /// The first pattern that matches the URL is replaced.
  final List<(RegExp, String)> pathRewrite;

  /// New domain (path) of `Set-Cookie` by old domain (path); `*` is any, and
  /// an empty value removes the attribute.
  final Map<String, String>? cookieDomainRewrite;
  final Map<String, String>? cookiePathRewrite;

  /// How long to wait for the target's answer.
  final Duration? proxyTimeout;

  bool get _isTls => target.scheme == 'https' || target.scheme == 'wss';

  bool matches(Uri url) => _matches(url, _urlText(url));

  /// Where a request for [url] goes.
  Uri targetOf(Uri url) {
    final base = Uri(scheme: _isTls ? 'https' : 'http', host: target.host, port: target.port);
    if (ignorePath) return base.resolve(_urlText(target));
    var text = _urlText(url);
    for (final (pattern, replacement) in pathRewrite) {
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      text = text.replaceRange(match.start, match.end, _expand(replacement, match));
      break;
    }
    if (!text.startsWith('/')) text = '/$text';
    if (prependPath && target.path.isNotEmpty && target.path != '/') {
      final prefix = target.path.endsWith('/') ? target.path.substring(0, target.path.length - 1) : target.path;
      text = '$prefix$text';
    }
    // Not `resolve`, which would drop `..` and read `//x` as a host.
    final query = text.indexOf('?');
    return base.replace(path: query < 0 ? text : text.substring(0, query), query: query < 0 ? null : text.substring(query + 1));
  }

  static String _urlText(Uri url) => '${url.path.isEmpty ? '/' : url.path}${url.hasQuery ? '?${url.query}' : ''}';

  /// `$1`, `$&` and `$$` in [replacement], as in `String.prototype.replace`.
  static String _expand(String replacement, RegExpMatch match) =>
      replacement.replaceAllMapped(RegExp(r'\$(\$|&|\d{1,2})'), (m) {
        final name = m[1]!;
        if (name == r'$') return r'$';
        if (name == '&') return match[0]!;
        final group = int.parse(name);
        return group == 0 || group > match.groupCount ? m[0]! : match[group] ?? '';
      });
}

/// Reads the proxy configuration [file]. Throws a [FormatException] for an
/// invalid one.
List<ProxyRule> loadProxyConfig(String file) {
  final f = File(file);
  if (!f.existsSync()) throw FormatException('Proxy configuration file $file does not exist.');
  final extension = file.substring(file.lastIndexOf('.') + 1).toLowerCase();
  if (const {'js', 'mjs', 'cjs', 'ts'}.contains(extension)) {
    throw FormatException('Proxy configuration file $file: JavaScript files are not supported; use a JSON file.');
  }
  final Object? json;
  try {
    json = jsonDecode(stripJsonComments(f.readAsStringSync()));
  } on FormatException catch (e) {
    throw FormatException('Proxy configuration file $file contains parse errors: ${e.message}');
  }
  return parseProxyConfig(json, where: normalizePath(file));
}

/// The rules of a decoded proxy configuration, in order.
List<ProxyRule> parseProxyConfig(Object? json, {String where = 'proxy configuration'}) {
  final entries = <(String, Object?)>[];
  if (json is List) {
    for (final entry in json) {
      if (entry is! Map<String, Object?>) throw FormatException('$where: expected a list of objects.');
      final context = entry['context'];
      final contexts = context is String ? [context] : context;
      if (contexts is! List || contexts.any((c) => c is! String)) {
        throw FormatException('$where: every entry of a list needs a "context" (a string or a list of strings).');
      }
      final options = {...entry}..remove('context');
      for (final c in contexts.cast<String>()) {
        entries.add((c, options));
      }
    }
  } else if (json is Map<String, Object?>) {
    json.forEach((key, value) => entries.add((key, value)));
  } else {
    throw FormatException('$where: expected an object or a list.');
  }
  return [for (final (context, options) in entries) _rule(context, options, '$where: "$context"')];
}

/// Options of webpack-dev-server and Vite without an effect here.
const Set<String> _ignored = {'logLevel', 'logger', 'timeout', 'followRedirects', 'agent', 'ssl', 'localAddress'};

ProxyRule _rule(String context, Object? json, String where) {
  final options = json is String ? <String, Object?>{'target': json} : json;
  if (options is! Map<String, Object?>) throw FormatException('$where must be an object or a URL.');

  T? read<T>(String name, String expected) {
    final value = options[name];
    if (value == null || value is T) return value as T?;
    throw FormatException('$where: "$name" must be $expected.');
  }

  bool flag(String name, {bool orElse = false}) => read<bool>(name, 'a boolean') ?? orElse;

  Map<String, String> strings(String name) {
    final value = read<Map<String, Object?>>(name, 'an object');
    return {for (final e in (value ?? const <String, Object?>{}).entries) e.key: '${e.value}'};
  }

  Map<String, String>? rewrite(String name) {
    final value = options[name];
    if (value == null || value == false) return null;
    return value is String ? {'*': value} : strings(name);
  }

  for (final name in options.keys) {
    if (!_known.contains(name) && !_ignored.contains(name)) {
      throw FormatException('$where: unknown option "$name".');
    }
  }

  final Uri target;
  final value = options['target'];
  if (value is String) {
    final uri = Uri.tryParse(value);
    if (uri == null || !const {'http', 'https', 'ws', 'wss'}.contains(uri.scheme) || uri.host.isEmpty) {
      throw FormatException('$where: invalid target "$value" (expected an http, https, ws or wss URL).');
    }
    target = uri;
  } else if (value is Map<String, Object?> && value['host'] is String) {
    final scheme = '${value['protocol'] ?? 'http'}'.replaceFirst(':', '');
    target = Uri(scheme: scheme, host: value['host'] as String, port: int.tryParse('${value['port'] ?? ''}'));
  } else {
    throw FormatException('$where needs a "target".');
  }

  final timeout = read<num>('proxyTimeout', 'a number of milliseconds');
  final List<(RegExp, String)> pathRewrite;
  final bool Function(Uri, String) matches;
  try {
    pathRewrite = [for (final e in strings('pathRewrite').entries) (RegExp(e.key), e.value)];
    matches = _matcher(context);
  } on FormatException catch (e) {
    throw FormatException('$where: invalid pattern: ${e.message}');
  }
  return ProxyRule._(context, matches,
      target: target,
      changeOrigin: flag('changeOrigin'),
      secure: flag('secure', orElse: true),
      ws: flag('ws') || target.scheme == 'ws' || target.scheme == 'wss',
      xfwd: flag('xfwd'),
      ignorePath: flag('ignorePath'),
      prependPath: flag('prependPath', orElse: true),
      autoRewrite: flag('autoRewrite'),
      hostRewrite: read<String>('hostRewrite', 'a string'),
      protocolRewrite: read<String>('protocolRewrite', 'a string'),
      auth: read<String>('auth', 'a string'),
      headers: strings('headers'),
      pathRewrite: pathRewrite,
      cookieDomainRewrite: rewrite('cookieDomainRewrite'),
      cookiePathRewrite: rewrite('cookiePathRewrite'),
      proxyTimeout: timeout == null ? null : Duration(milliseconds: timeout.toInt()));
}

const Set<String> _known = {
  'target',
  'changeOrigin',
  'secure',
  'ws',
  'xfwd',
  'ignorePath',
  'prependPath',
  'autoRewrite',
  'hostRewrite',
  'protocolRewrite',
  'auth',
  'headers',
  'pathRewrite',
  'cookieDomainRewrite',
  'cookiePathRewrite',
  'proxyTimeout',
};

bool Function(Uri, String) _matcher(String context) {
  if (context.startsWith('^')) {
    final regex = RegExp(context);
    return (_, text) => regex.hasMatch(text);
  }
  if (context.contains(RegExp(r'[*?{}\[\]!()]'))) {
    final negated = context.startsWith('!');
    final regex = RegExp('^${_globSource(negated ? context.substring(1) : context)}\$');
    return (url, _) => regex.hasMatch(url.path) != negated;
  }
  return (_, text) => text.startsWith(context);
}

/// The regular expression of [glob]: `**` (whole segments), `*`, `?`,
/// `[...]` and `{a,b}`. Wildcards do not match a leading dot of a segment.
String _globSource(String glob) {
  final out = StringBuffer();
  var braces = 0;
  for (var i = 0; i < glob.length; i++) {
    final c = glob[i];
    final atStart = i == 0 || glob[i - 1] == '/';
    if (atStart && glob.startsWith('**', i) && (i + 2 == glob.length || glob[i + 2] == '/')) {
      if (i + 2 == glob.length) {
        // `/api/**` matches `/api` too.
        final text = out.toString();
        out.clear();
        if (text.endsWith('/')) {
          out.write('${text.substring(0, text.length - 1)}(?:/(?!\\.)(?:(?!/\\.).)*)?');
        } else {
          out.write('$text(?!\\.)(?:(?!/\\.).)*');
        }
      } else {
        out.write(r'(?:(?!\.)[^/]*/)*');
      }
      i += 2;
      continue;
    }
    switch (c) {
      case '*':
        while (i + 1 < glob.length && glob[i + 1] == '*') {
          i++;
        }
        out.write(atStart ? r'(?!\.)[^/]+' : '[^/]*');
      case '?':
        out.write(atStart ? r'(?!\.)[^/]' : '[^/]');
      case '{':
        braces++;
        out.write('(?:');
      case '}' when braces > 0:
        braces--;
        out.write(')');
      case ',' when braces > 0:
        out.write('|');
      case '[' when glob.indexOf(']', i + 2) > 0:
        final end = glob.indexOf(']', i + 2);
        final body = glob.substring(i + 1, end).replaceAll(r'\', r'\\');
        out.write(body.startsWith('!') ? '[^${body.substring(1)}]' : '[$body]');
        i = end;
      default:
        out.write(RegExp.escape(c));
    }
  }
  if (braces > 0) throw FormatException('unbalanced braces in "$glob"');
  return out.toString();
}

/// [source] without `//` and `/* */` comments and trailing commas (outside
/// strings), at the same offsets.
String stripJsonComments(String source) {
  final out = StringBuffer();
  // The code since a comma that may be a trailing one (empty when none).
  var pending = '';
  void write(String text) {
    if (pending.isEmpty) {
      out.write(text);
    } else {
      pending += text;
    }
  }

  void flush({required bool dropComma}) {
    if (pending.isEmpty) return;
    out.write(dropComma ? ' ${pending.substring(1)}' : pending);
    pending = '';
  }

  final blank = RegExp(r'[^\r\n]');
  for (var i = 0; i < source.length;) {
    final c = source[i];
    if (source.startsWith('//', i) || source.startsWith('/*', i)) {
      final block = source[i + 1] == '*';
      var end = source.indexOf(block ? '*/' : '\n', i + 2);
      end = end < 0 ? source.length : (block ? end + 2 : end);
      write(source.substring(i, end).replaceAll(blank, ' '));
      i = end;
    } else if (c == '"') {
      flush(dropComma: false);
      var end = i + 1;
      while (end < source.length && source[end] != '"') {
        end += source[end] == r'\' ? 2 : 1;
      }
      end = end >= source.length ? source.length : end + 1;
      out.write(source.substring(i, end));
      i = end;
    } else {
      if (c == ',') {
        flush(dropComma: false);
        pending = ',';
      } else if (c.trim().isEmpty) {
        write(c);
      } else {
        flush(dropComma: c == '}' || c == ']');
        out.write(c);
      }
      i++;
    }
  }
  flush(dropComma: false);
  return out.toString();
}

/// Headers that describe one connection, not the message.
const Set<String> _connectionHeaders = {
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'proxy-connection',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
};

/// Forwards the requests that match one of its [rules].
class DevProxy {
  DevProxy(this.rules);

  final List<ProxyRule> rules;
  final Map<bool, HttpClient> _clients = {};

  /// Both ends of the open WebSocket connections.
  final Set<Socket> _sockets = {};

  /// Answers [request] when a rule matches it; returns whether one did.
  /// [scheme] is the one of the dev server. Throws an [IOException] when the
  /// target cannot be reached.
  Future<bool> handle(HttpRequest request, {String scheme = 'http'}) async {
    for (final rule in rules) {
      if (!rule.matches(request.uri)) continue;
      final upgrade = request.headers.value(HttpHeaders.upgradeHeader)?.toLowerCase() == 'websocket';
      if (upgrade) {
        if (!rule.ws) continue;
        await _forwardWebSocket(request, rule, scheme);
      } else {
        await _forward(request, rule, scheme);
      }
      return true;
    }
    return false;
  }

  /// The headers sent to the target, without those of the connection.
  Map<String, List<String>> _requestHeaders(HttpRequest request, ProxyRule rule, Uri target, String scheme) {
    final headers = <String, List<String>>{};
    request.headers.forEach((name, values) {
      if (!_connectionHeaders.contains(name)) headers[name] = [...values];
    });
    if (rule.changeOrigin) headers['host'] = [target.hasPort ? '${target.host}:${target.port}' : target.host];
    final auth = rule.auth;
    if (auth != null) headers['authorization'] = ['Basic ${base64Encode(utf8.encode(auth))}'];
    if (rule.xfwd) {
      void append(String name, String value) =>
          headers[name] = [[...?headers[name], value].join(',')];
      final connection = request.connectionInfo;
      if (connection != null) {
        append('x-forwarded-for', connection.remoteAddress.address);
        append('x-forwarded-port', '${connection.localPort}');
      }
      append('x-forwarded-proto', scheme);
      final host = request.headers.value(HttpHeaders.hostHeader);
      if (host != null) headers.putIfAbsent('x-forwarded-host', () => [host]);
    }
    rule.headers.forEach((name, value) => headers[name.toLowerCase()] = [value]);
    return headers;
  }

  Future<void> _forward(HttpRequest request, ProxyRule rule, String scheme) async {
    final client = _clients.putIfAbsent(
        rule.secure,
        () => HttpClient()
          // Bodies are forwarded as they are.
          ..autoUncompress = false
          ..badCertificateCallback = rule.secure ? null : (_, __, ___) => true);
    final target = rule.targetOf(request.uri);
    final out = await client.openUrl(request.method, target);
    out.followRedirects = false;
    out.headers
      ..removeAll(HttpHeaders.acceptEncodingHeader)
      ..removeAll(HttpHeaders.userAgentHeader);
    _requestHeaders(request, rule, target, scheme).forEach((name, values) {
      if (name == HttpHeaders.contentLengthHeader) return;
      out.headers.set(name, values.length == 1 ? values.first : values);
    });
    final hasBody = request.contentLength > 0 || request.headers.chunkedTransferEncoding;
    out.contentLength = request.headers.chunkedTransferEncoding ? -1 : (hasBody ? request.contentLength : 0);
    if (hasBody) await out.addStream(request);
    var answer = out.close();
    final timeout = rule.proxyTimeout;
    if (timeout != null) {
      answer = answer.timeout(timeout, onTimeout: () {
        out.abort();
        throw HttpException('no answer after ${timeout.inMilliseconds} ms', uri: target);
      });
    }
    final res = await answer;

    final r = request.response
      ..statusCode = res.statusCode
      ..reasonPhrase = res.reasonPhrase
      // Event streams must not wait for a full buffer.
      ..bufferOutput = false;
    r.headers.removeAll(HttpHeaders.contentTypeHeader);
    res.headers.forEach((name, values) {
      if (_connectionHeaders.contains(name)) return;
      for (final value in values) {
        r.headers.add(name, _responseHeader(name, value, request, rule, target), preserveHeaderCase: true);
      }
    });
    if (res.contentLength >= 0) r.contentLength = res.contentLength;
    // A HEAD answer has the length of the GET one and no body.
    if (request.method != 'HEAD') await r.addStream(res);
    await r.close();
  }

  static String _responseHeader(String name, String value, HttpRequest request, ProxyRule rule, Uri target) {
    if (name == HttpHeaders.setCookieHeader) {
      var cookie = value;
      for (final (attribute, rewrites) in [('domain', rule.cookieDomainRewrite), ('path', rule.cookiePathRewrite)]) {
        if (rewrites == null) continue;
        cookie = cookie.replaceFirstMapped(RegExp('(;\\s*$attribute=)([^;]+)', caseSensitive: false), (m) {
          final replacement = rewrites[m[2]] ?? rewrites['*'];
          if (replacement == null) return m[0]!;
          return replacement.isEmpty ? '' : '${m[1]}$replacement';
        });
      }
      return cookie;
    }
    if (name == HttpHeaders.locationHeader &&
        (rule.hostRewrite != null || rule.autoRewrite || rule.protocolRewrite != null)) {
      final location = Uri.tryParse(value);
      // Only redirects to the target itself.
      if (location == null || location.host != target.host || location.port != target.port) return value;
      final host = rule.hostRewrite ?? (rule.autoRewrite ? request.headers.value(HttpHeaders.hostHeader) : null);
      var rewritten = location;
      if (host != null) {
        final authority = Uri.parse('//$host');
        rewritten = Uri(
            scheme: location.scheme,
            userInfo: location.userInfo,
            host: authority.host,
            port: authority.hasPort ? authority.port : null,
            path: location.path,
            query: location.hasQuery ? location.query : null,
            fragment: location.hasFragment ? location.fragment : null);
      }
      final protocol = rule.protocolRewrite;
      if (protocol != null) rewritten = rewritten.replace(scheme: protocol.replaceFirst(':', ''));
      return '$rewritten';
    }
    return value;
  }

  /// Connects the two sockets: the target answers the handshake, and frames
  /// pass through unread.
  Future<void> _forwardWebSocket(HttpRequest request, ProxyRule rule, String scheme) async {
    final target = rule.targetOf(request.uri);
    final Socket out = rule._isTls
        ? await SecureSocket.connect(target.host, target.port, onBadCertificate: rule.secure ? null : (_) => true)
        : await Socket.connect(target.host, target.port);
    out.setOption(SocketOption.tcpNoDelay, true);
    final head = StringBuffer('${request.method} ${ProxyRule._urlText(target)} HTTP/1.1\r\n')
      ..write('connection: Upgrade\r\nupgrade: websocket\r\n');
    _requestHeaders(request, rule, target, scheme).forEach((name, values) {
      for (final value in values) {
        head.write('$name: $value\r\n');
      }
    });
    out.add(latin1.encode('$head\r\n'));
    final browser = await request.response.detachSocket(writeHeaders: false);
    _sockets.addAll([browser, out]);

    void connect(Socket from, Socket to) {
      void end() {
        for (final socket in [from, to]) {
          _sockets.remove(socket);
          socket.destroy();
        }
      }

      // Errors of either side (a reset connection) end both.
      unawaited(to.done.then((_) {}, onError: (Object _) => end()));
      from.listen(to.add, onError: (Object _) => end(), onDone: () {
        to.flush().then((_) => end(), onError: (Object _) => end());
      });
    }

    connect(browser, out);
    connect(out, browser);
  }

  void close() {
    for (final client in _clients.values) {
      client.close(force: true);
    }
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
  }
}
