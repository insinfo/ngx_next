// Content types for files served by `ngx serve`.

const Map<String, String> _types = {
  'html': 'text/html; charset=utf-8',
  'htm': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'map': 'application/json; charset=utf-8',
  'webmanifest': 'application/manifest+json; charset=utf-8',
  'txt': 'text/plain; charset=utf-8',
  'dart': 'text/plain; charset=utf-8',
  'xml': 'application/xml; charset=utf-8',
  'svg': 'image/svg+xml',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'avif': 'image/avif',
  'ico': 'image/x-icon',
  'wasm': 'application/wasm',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'mp4': 'video/mp4',
  'webm': 'video/webm',
  'mp3': 'audio/mpeg',
  'pdf': 'application/pdf',
};

/// Content type for [path] (a URL path or a file path) by extension
/// (`application/octet-stream` if unknown).
String contentTypeFor(String path) {
  // Both separators: Windows file paths use backslashes.
  final slash = path.lastIndexOf(RegExp(r'[\\/]'));
  final dot = path.lastIndexOf('.');
  if (dot <= slash) return 'application/octet-stream';
  return _types[path.substring(dot + 1).toLowerCase()] ?? 'application/octet-stream';
}
