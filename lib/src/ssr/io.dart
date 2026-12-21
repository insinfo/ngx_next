// The server engine for `dart:io` servers: port of @angular/ssr/node
// (angular-cli/packages/angular/ssr/node/src/app-engine.ts, request.ts,
// response.ts, environment-options.ts, 22.3.0), with `HttpRequest` and
// `HttpResponse` for Node's `IncomingMessage` and `ServerResponse`.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Not ported: `attachNodeGlobalErrorHandlers` (Node's unhandled rejections;
// a Dart server runs its handlers in a zone of its own), HTTP/2 (`dart:io`
// serves HTTP/1.1).
import 'dart:async';
import 'dart:io';

import 'app_engine.dart';
import 'fetch.dart';
import 'io_connections.dart';
import 'io_errors.dart';
import 'validation.dart';

/// The server engine of a `dart:io` server (Angular's
/// `AngularNodeAppEngine`): [AngularAppEngine] with the requests of
/// `dart:io`, `allowedHosts` and `trustProxyHeaders` from the
/// `NG_ALLOWED_HOSTS` and `NG_TRUST_PROXY_HEADERS` environment variables when
/// the options do not have them.
///
/// [secure] tells whether the server serves HTTPS (Node reads it from the
/// socket, which `dart:io` does not expose): the protocol of the URLs of the
/// requests without a trusted proxy header.
///
/// Creating it attaches the global error handlers
/// ([attachNodeGlobalErrorHandlers], as Angular does): in the program of the
/// server that `ngx build` and `ngx serve` generate, an error nobody handles
/// (an HTTP error without an error callback during the rendering, for
/// instance) is logged and the server goes on.
class AngularIoAppEngine {
  AngularIoAppEngine([AngularAppEngineOptions? options, Map<String, String>? environment, this.secure = false])
      : _trustProxyHeaders = options?.trustProxyHeaders ?? _arrayFromEnv('NG_TRUST_PROXY_HEADERS', environment) {
    _engine = AngularAppEngine(AngularAppEngineOptions(
      allowedHosts: options?.allowedHosts ?? _arrayFromEnv('NG_ALLOWED_HOSTS', environment),
      trustProxyHeaders: _trustProxyHeaders,
    ));
    attachNodeGlobalErrorHandlers();
  }

  late final AngularAppEngine _engine;
  final Object? _trustProxyHeaders;
  final bool secure;

  /// The response to [request] (an `HttpRequest`, or a [Request]), or null
  /// when no application answers it.
  Future<Response?> handle(Object request, [Object? requestContext]) => _engine.handle(
      request is Request
          ? request
          : createWebRequestFromHttpRequest(request as HttpRequest, trustProxyHeaders: _trustProxyHeaders, secure: secure),
      requestContext);
}

List<String>? _arrayFromEnv(String name, Map<String, String>? environment) {
  final value = (environment ?? Platform.environment)[name];
  if (value == null || value.isEmpty) return null;
  return [for (final v in value.split(',')) if (v.trim().isNotEmpty) v.trim()];
}

/// The [Request] of the `dart:io` [request] (Angular's
/// `createWebRequestFromNodeRequest`): its URL from its trusted proxy
/// headers, its headers, its body (not for `GET` and `HEAD`), and a signal
/// aborted when the client goes away.
Request createWebRequestFromHttpRequest(HttpRequest request, {Object? trustProxyHeaders, bool secure = false}) {
  final trusted = normalizeTrustProxyHeaders(trustProxyHeaders);
  final headers = Headers();
  request.headers.forEach((name, values) {
    for (final v in values) {
      headers.append(name, v);
    }
  });
  final controller = AbortController();
  // The client closes the connection before the response is written (the
  // connections of an [AngularServerSocket] are followed; `dart:io` reports
  // nothing of the others), or the response fails: the request is aborted.
  var responded = false;
  unawaited(request.response.done.then<void>((_) => responded = true, onError: (Object _) => controller.abort()));
  final closed = connectionClosed(_connectionInfo(request));
  if (closed != null) {
    unawaited(closed.then((_) {
      if (!responded) controller.abort();
    }));
  }
  final withBody = request.method != 'GET' && request.method != 'HEAD';
  final referer = request.headers.value(HttpHeaders.refererHeader);
  return Request(createRequestUrl(request, trusted, secure: secure),
      method: request.method,
      headers: headers,
      body: withBody ? request : null,
      signal: controller.signal,
      // Only a URL (WHATWG `URL.canParse`).
      referrer: referer != null && (Uri.tryParse(referer)?.hasScheme ?? false) ? referer : 'about:client');
}

/// The URL of [request], with the protocol, host and port of the trusted
/// proxy headers (`Forwarded`, `X-Forwarded-Proto`, `X-Forwarded-Host`,
/// `X-Forwarded-Port`) when there are. Not `HttpRequest.requestedUri`, which
/// reads proxy headers whether they are trusted or not.
Uri createRequestUrl(HttpRequest request, Set<String> trustProxyHeaders, {bool secure = false}) {
  String? proxyHeader(String name) =>
      isProxyHeaderAllowed(name, trustProxyHeaders) ? getFirstHeaderValue(request.headers[name]?.join(',')) : null;
  final forwarded = parseForwardedHeader(proxyHeader('forwarded'));
  final protocol = forwarded['proto'] ?? proxyHeader('x-forwarded-proto') ?? (secure ? 'https' : 'http');
  final host = forwarded['host'] ?? proxyHeader('x-forwarded-host') ?? request.headers.value(HttpHeaders.hostHeader);
  var hostWithPort = host ?? '';
  if (host == null || !host.contains(':')) {
    final port = proxyHeader('x-forwarded-port');
    if (port != null && port.isNotEmpty) hostWithPort = '$hostWithPort:$port';
  }
  final url = Uri.parse('$protocol://$hostWithPort${request.uri}');
  // An HTTP URL has at least the path `/`.
  return url.path.isEmpty ? url.replace(path: '/') : url;
}

/// Writes [source] to [destination] (Angular's `writeResponseToNodeResponse`):
/// its status, its headers (`Set-Cookie` with all its values) and its body,
/// as it streams; the body stops being read when the client goes away.
Future<void> writeResponseToHttpResponse(Response source, HttpResponse destination) async {
  destination.statusCode = source.status;
  // The default headers of dart:io (its content type) are not those of the
  // response; its transfer encoding stays.
  final chunked = destination.headers.chunkedTransferEncoding;
  destination.headers
    ..clear()
    ..chunkedTransferEncoding = chunked;
  var cookieHeaderSet = false;
  for (final MapEntry(key: name, value: value) in source.headers.entries()) {
    if (name == 'set-cookie') {
      // Each cookie on its own line: joined cookies would be wrong.
      if (cookieHeaderSet) continue;
      for (final cookie in source.headers.getSetCookie()) {
        destination.headers.add(name, cookie);
      }
      cookieHeaderSet = true;
    } else if (name == 'content-length') {
      destination.contentLength = int.tryParse(value) ?? -1;
    } else {
      destination.headers.set(name, value);
    }
  }
  final body = source.body;
  if (body == null) {
    await _closeQuietly(destination);
    return;
  }
  // `addStream` writes the body as the client reads it (back pressure), and
  // stops reading it when the connection closes. An error of the body ends
  // the response with `Internal server error.` (the error does not reach
  // `addStream`, which would drop the connection).
  var bodyFailed = false;
  late StreamSubscription<List<int>> subscription;
  final checkedBody = StreamController<List<int>>(sync: true);
  checkedBody
    ..onListen = () {
      subscription = body.listen(checkedBody.add, onError: (Object _) {
        bodyFailed = true;
        unawaited(subscription.cancel());
        unawaited(checkedBody.close());
      }, onDone: checkedBody.close);
    }
    ..onPause = (() => subscription.pause())
    ..onResume = (() => subscription.resume())
    ..onCancel = (() => subscription.cancel());
  try {
    await destination.addStream(checkedBody.stream);
    if (bodyFailed) destination.write('Internal server error.');
  } catch (_) {
    // The connection is closed: the client went away.
  }
  await _closeQuietly(destination);
}

Future<void> _closeQuietly(HttpResponse response) async {
  try {
    await response.close();
  } catch (_) {
    // The connection is closed: the client went away.
  }
}

HttpConnectionInfo? _connectionInfo(HttpRequest request) {
  try {
    return request.connectionInfo;
  } on Object {
    // The connection is closed.
    return null;
  }
}
