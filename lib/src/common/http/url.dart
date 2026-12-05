// WHATWG URL parsing semantics needed by the http package (the parts of
// `new URL(input, base)` that Dart's `Uri` does not implement): leading and
// trailing C0/space stripping, tab/newline removal, backslashes as path
// separators for special schemes and scheme-relative inputs such as
// `http:path`. Used for same-origin checks (XSRF) and server-side URL
// resolution, where a different interpretation than the browser's would be
// a security problem.
import '../../core/di/injector.dart';
import 'platform/platform.dart' as platform;

const Set<String> _specialSchemes = {'http', 'https', 'ws', 'wss', 'ftp', 'file'};

final RegExp _schemeRe = RegExp(r'^([a-zA-Z][a-zA-Z0-9+\-.]*):');
final RegExp _tabOrNewline = RegExp(r'[\t\n\r]');

const Map<String, int> _defaultPorts = {'http': 80, 'https': 443, 'ws': 80, 'wss': 443, 'ftp': 21};

/// Parses [input] like `new URL(input, base)`. Throws [FormatException]
/// when the URL is invalid (JS throws `TypeError`).
Uri parseWhatwgUrl(String input, [Uri? base]) {
  var s = _trimC0(input).replaceAll(_tabOrNewline, '');
  final m = _schemeRe.firstMatch(s);
  final scheme = m?.group(1)!.toLowerCase();
  final effectiveScheme = scheme ?? base?.scheme.toLowerCase();
  final special = effectiveScheme != null && _specialSchemes.contains(effectiveScheme);
  if (special) s = _backslashesToSlashes(s);
  Uri result;
  if (scheme != null) {
    final rest = s.substring(m!.end);
    if (special && !rest.startsWith('//')) {
      if (base != null && base.scheme.toLowerCase() == scheme) {
        // `http:path` relative to an http base.
        result = base.resolve(rest);
      } else {
        // "special authority ignore slashes": `http:host/path`.
        result = Uri.parse('$scheme://${rest.replaceFirst(RegExp(r'^/*'), '')}');
      }
    } else {
      result = Uri.parse(s);
    }
  } else {
    if (base == null) throw FormatException('Invalid URL', input);
    result = base.resolve(s);
  }
  if ((special && result.host.isEmpty && result.scheme != 'file') || (result.hasPort && result.port > 65535)) {
    throw FormatException('Invalid URL', input);
  }
  return result;
}

String _trimC0(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && s.codeUnitAt(start) <= 0x20) {
    start++;
  }
  while (end > start && s.codeUnitAt(end - 1) <= 0x20) {
    end--;
  }
  return s.substring(start, end);
}

String _backslashesToSlashes(String s) {
  if (!s.contains(r'\')) return s;
  var end = s.length;
  final q = s.indexOf('?');
  final h = s.indexOf('#');
  if (q >= 0) end = q;
  if (h >= 0 && h < end) end = h;
  return s.substring(0, end).replaceAll(r'\', '/') + s.substring(end);
}

/// The serialized origin of [uri] (`URL.prototype.origin`), or `'null'`
/// for opaque origins.
String urlOrigin(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (!_specialSchemes.contains(scheme) || scheme == 'file') return 'null';
  final port = uri.hasPort && _defaultPorts[scheme] != uri.port ? ':${uri.port}' : '';
  return '$scheme://${uri.host.toLowerCase()}$port';
}

/// The URL of the current page (Angular's `PlatformLocation.href`), used by
/// the XSRF interceptor for same-origin checks. In the browser it is
/// `window.location.href`; the server providers (`serverHttpProviders()`)
/// derive it from the URL being rendered. Returns null when unknown.
///
/// TODO(http): replace with `PlatformLocation` once `@angular/common`'s
/// location services are ported.
// ignore: constant_identifier_names
const InjectionToken<String? Function()> HTTP_LOCATION_HREF =
    InjectionToken<String? Function()>('HTTP_LOCATION_HREF', factory: _defaultLocationHref);

String? Function() _defaultLocationHref() => platform.locationHref;
