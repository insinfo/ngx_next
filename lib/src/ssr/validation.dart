// Port of the request validation of @angular/ssr
// (angular-cli/packages/angular/ssr/src/utils/validation.ts, 22.3.0): the
// hosts a request may name (`allowedHosts`, against server-side request
// forgery) and the proxy headers it may have (`trustProxyHeaders`).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import '../common/util/console.dart';
import 'fetch.dart';

const String _trustAllProxyHeaders = '*';
const List<String> _hostHeadersToValidate = ['host', 'x-forwarded-host'];
final RegExp _validPort = RegExp(r'^\d+$');
final RegExp _validProto = RegExp(r'^https?$', caseSensitive: false);
final RegExp _validPrefix = RegExp(r'^\/([a-z0-9_-]+\/)*[a-z0-9_-]*$', caseSensitive: false);

/// The first of the comma-separated values of [value], trimmed.
String? getFirstHeaderValue(Object? value) {
  if (value == null) return null;
  final text = value is List ? value.join(',') : '$value';
  return text.split(',').first.trim();
}

/// Validates the host headers, the proxy headers and the URL of [request];
/// throws a [FormatException] with the reason.
void validateRequest(Request request, Set<String> allowedHosts, bool disableHostCheck) {
  _validateHeaders(request, allowedHosts, disableHostCheck);
  if (!disableHostCheck) validateUrl(request.url, allowedHosts);
}

/// Validates the hostname of [url].
void validateUrl(Uri url, Set<String> allowedHosts) {
  if (!isHostAllowed(url.host, allowedHosts)) {
    throw FormatException('URL with hostname "${url.host}" is not allowed.');
  }
}

/// [request] without the proxy headers that [trustProxyHeaders] does not
/// allow (with a warning for each).
Request sanitizeRequestHeaders(Request request, Set<String> trustProxyHeaders) {
  var deleted = false;
  final headers = Headers();
  for (final MapEntry(:key, :value) in request.headers.entries()) {
    final isProxyHeader = key == 'forwarded' || key.startsWith('x-forwarded-');
    if (isProxyHeader && !isProxyHeaderAllowed(key, trustProxyHeaders)) {
      consoleWarn('Received "$key" header but "trustProxyHeaders" was not set up to allow it.\n'
          'For more information, see https://angular.dev/best-practices/security#configuring-trusted-proxy-headers');
      deleted = true;
    } else {
      headers.append(key, value);
    }
  }
  return deleted ? request.withHeaders(headers) : request;
}

void _verifyHostAllowed(String headerName, String headerValue, Set<String> allowedHosts) {
  final Uri url;
  try {
    url = Uri.parse('http://$headerValue');
    // Like the WHATWG URL parser: a host is required, and ports are numbers.
    if (url.host.isEmpty) throw const FormatException();
  } on FormatException {
    throw FormatException('Header "$headerName" contains an invalid value and cannot be parsed.');
  }
  final path = url.path.isEmpty ? '/' : url.path;
  if (path != '/' || url.hasQuery || url.hasFragment || url.userInfo.isNotEmpty) {
    throw FormatException('Header "$headerName" with value "$headerValue" contains characters that are not allowed.');
  }
  if (!isHostAllowed(url.host, allowedHosts)) {
    throw FormatException('Header "$headerName" with value "$headerValue" is not allowed.');
  }
}

/// Whether [hostname] is one of [allowedHosts]: itself, `*`, or under a
/// `*.<domain>`.
bool isHostAllowed(String hostname, Set<String> allowedHosts) {
  if (allowedHosts.contains('*') || allowedHosts.contains(hostname)) return true;
  for (final allowed in allowedHosts) {
    if (!allowed.startsWith('*.')) continue;
    if (hostname.endsWith(allowed.substring(1))) return true;
  }
  return false;
}

void _validateHeaders(Request request, Set<String> allowedHosts, bool disableHostCheck) {
  final headers = request.headers;
  for (final name in _hostHeadersToValidate) {
    final value = getFirstHeaderValue(headers.get(name));
    if (value != null && value.isNotEmpty && !disableHostCheck) _verifyHostAllowed(name, value, allowedHosts);
  }
  final forwarded = headers.get('forwarded');
  if (forwarded != null && forwarded.isNotEmpty) {
    final params = parseForwardedHeader(forwarded);
    final host = params['host'];
    if (host != null && host.isNotEmpty && !disableHostCheck) _verifyHostAllowed('Forwarded "host"', host, allowedHosts);
    final proto = params['proto'];
    if (proto != null && proto.isNotEmpty && !_validProto.hasMatch(proto)) {
      throw const FormatException('Header "forwarded" proto parameter must be either "http" or "https".');
    }
  }
  final port = getFirstHeaderValue(headers.get('x-forwarded-port'));
  if (port != null && port.isNotEmpty && !_validPort.hasMatch(port)) {
    throw const FormatException('Header "x-forwarded-port" must be a numeric value.');
  }
  final proto = getFirstHeaderValue(headers.get('x-forwarded-proto'));
  if (proto != null && proto.isNotEmpty && !_validProto.hasMatch(proto)) {
    throw const FormatException('Header "x-forwarded-proto" must be either "http" or "https".');
  }
  final prefix = getFirstHeaderValue(headers.get('x-forwarded-prefix'));
  if (prefix != null && prefix.isNotEmpty && !_validPrefix.hasMatch(prefix)) {
    throw const FormatException('Header "x-forwarded-prefix" is invalid. It must start with a "/" and contain '
        'only alphanumeric characters, hyphens, and underscores, separated by single slashes.');
  }
}

/// Whether the proxy header [headerName] is trusted.
bool isProxyHeaderAllowed(String headerName, Set<String> trustProxyHeaders) =>
    trustProxyHeaders.contains(_trustAllProxyHeaders) || trustProxyHeaders.contains(headerName.toLowerCase());

/// The trusted proxy headers of the option `trustProxyHeaders` (a bool or
/// a list of header names).
Set<String> normalizeTrustProxyHeaders(Object? trustProxyHeaders) {
  if (trustProxyHeaders == null || trustProxyHeaders == false) return {};
  if (trustProxyHeaders == true) return {_trustAllProxyHeaders};
  final normalized = <String>{};
  for (final header in (trustProxyHeaders as Iterable).cast<String>()) {
    final lower = header.toLowerCase();
    if (lower == _trustAllProxyHeaders) {
      throw ArgumentError('"$_trustAllProxyHeaders" is not allowed as a value for the "trustProxyHeaders" option.');
    }
    if (lower != 'forwarded' && !lower.startsWith('x-forwarded-')) {
      throw ArgumentError(
          '"$header" is not a valid proxy header. Trusted proxy headers must be "forwarded" or start with "x-forwarded-".');
    }
    normalized.add(lower);
  }
  return normalized;
}

/// The parameters of the first element of the `Forwarded` header [value]
/// (RFC 7239), by lowercase name.
Map<String, String> parseForwardedHeader(String? value) {
  if (value == null || value.isEmpty) return {};
  final params = <String, String>{};
  var inQuotes = false;
  var escaped = false;
  var key = StringBuffer();
  var current = StringBuffer();
  var parsingValue = false;
  var keyEnded = false;
  var valueEnded = false;
  void add() {
    if (!parsingValue) return;
    final k = key.toString().trim().toLowerCase();
    if (k.isNotEmpty) params[k] = current.toString();
  }

  for (final char in value.split('')) {
    if (escaped) {
      escaped = false;
      (parsingValue ? current : key).write(char);
      continue;
    }
    if (char == r'\') {
      if (inQuotes) {
        escaped = true;
      } else {
        (parsingValue ? current : key).write(char);
      }
      continue;
    }
    if (char == '"') {
      inQuotes = !inQuotes;
      continue;
    }
    if (inQuotes) {
      (parsingValue ? current : key).write(char);
      continue;
    }
    if (char == ',') {
      add();
      return params;
    }
    if (char == ';') {
      add();
      key = StringBuffer();
      current = StringBuffer();
      parsingValue = false;
      keyEnded = false;
      valueEnded = false;
      continue;
    }
    if (char == '=') {
      if (!parsingValue) {
        parsingValue = true;
      } else {
        current.write(char);
      }
      continue;
    }
    if (char == ' ' || char == '\t') {
      if (parsingValue) {
        if (current.isNotEmpty) valueEnded = true;
      } else if (key.isNotEmpty) {
        keyEnded = true;
      }
      continue;
    }
    if (parsingValue) {
      if (!valueEnded) current.write(char);
    } else if (keyEnded) {
      key = StringBuffer(char);
      keyEnded = false;
    } else {
      key.write(char);
    }
  }
  if (key.isNotEmpty || current.isNotEmpty || parsingValue) add();
  return params;
}
