// Port of angular/packages/common/src/directives/ng_optimized_image/url.ts.

final RegExp _absoluteUrl = RegExp('^https?://');

/// [src] resolved against [base].
Uri getUrl(String src, String base) => isAbsoluteUrl(src) ? Uri.parse(src) : Uri.parse(base).resolve(src);

/// Whether [src] starts with `http://` or `https://`.
bool isAbsoluteUrl(String src) => _absoluteUrl.hasMatch(src);

/// The host name of [url]; a relative URL is returned as is.
String extractHostname(String url) => isAbsoluteUrl(url) ? Uri.parse(url).host : url;

/// Whether [path] is an absolute URL.
bool isValidPath(String path) {
  final uri = Uri.tryParse(path.trim());
  return uri != null && uri.hasScheme && (!isAbsoluteUrl(path.trim()) || uri.host.isNotEmpty);
}

String normalizePath(String path) => path.endsWith('/') ? path.substring(0, path.length - 1) : path;

String normalizeSrc(String src) => src.startsWith('/') ? src.substring(1) : src;

final RegExp _cssStringEnd = RegExp('[\n\r\f\x00]');

/// [input] for a double-quoted CSS string.
String escapeCssUrl(String input) =>
    // Backslashes first: the others are added here. Newlines and null end a
    // CSS string, and are invalid in URLs.
    input.replaceAll(r'\', r'\\').replaceAll(_cssStringEnd, '').replaceAll('"', r'\"');
