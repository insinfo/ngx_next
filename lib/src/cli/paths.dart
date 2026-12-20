// File path helpers for the ngx CLI (no dependency on package:path).
//
// Paths handed to the dev server come from many places: the command line,
// the OS file watcher, package_config.json, compiler output (paths or file
// URIs). On Windows they may mix `\` and `/`, differ in drive letter case,
// or be rooted without a drive (`\src`). These helpers normalize them to
// one spelling with the platform separator, so they can be compared and
// joined reliably.
//
// Every function takes an optional `windows` flag (default: the host
// platform) so the Windows rules can be tested on any OS.
import 'dart:io';

const int _slash = 0x2F; // /
const int _backslash = 0x5C; // \
const int _colon = 0x3A; // :

bool _isWindows(bool? windows) => windows ?? Platform.isWindows;

/// The platform separator (`\` on Windows, `/` elsewhere).
String pathSeparator({bool? windows}) => _isWindows(windows) ? r'\' : '/';

/// Whether [codeUnit] separates path segments (`/`, and also `\` on Windows).
bool isPathSeparator(int codeUnit, {bool? windows}) =>
    codeUnit == _slash || (codeUnit == _backslash && _isWindows(windows));

bool _isDriveLetter(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

/// Length of the root of [path]: `/` (POSIX); `C:\`, `C:` (drive-relative),
/// `\` (rooted on the current drive) or `\\server\share\` (UNC, including
/// `\\?\C:\`) on Windows. 0 for relative paths.
int rootLength(String path, {bool? windows}) {
  if (path.isEmpty) return 0;
  final win = _isWindows(windows);
  final c0 = path.codeUnitAt(0);
  if (!win) return c0 == _slash ? 1 : 0;
  if (isPathSeparator(c0, windows: true)) {
    if (path.length < 2 || !isPathSeparator(path.codeUnitAt(1), windows: true)) return 1;
    // UNC: \\server\share\ (the root includes the share).
    var i = 2;
    for (var part = 0; part < 2; part++) {
      while (i < path.length && !isPathSeparator(path.codeUnitAt(i), windows: true)) {
        i++;
      }
      if (i < path.length) i++; // The separator after server / share.
    }
    return i;
  }
  if (path.length >= 2 && _isDriveLetter(c0) && path.codeUnitAt(1) == _colon) {
    return path.length >= 3 && isPathSeparator(path.codeUnitAt(2), windows: true) ? 3 : 2;
  }
  return 0;
}

/// Whether [path] is absolute: `/x` on POSIX; `C:\x`, `C:/x` or
/// `\\server\share` on Windows. A Windows path rooted without a drive
/// (`\x`) or drive-relative (`C:x`) is not absolute: it depends on the
/// current drive or directory (see [absolutePath]).
bool isAbsolutePath(String path, {bool? windows}) {
  final win = _isWindows(windows);
  final root = rootLength(path, windows: win);
  if (!win) return root > 0;
  if (root == 0) return false;
  if (root >= 2 &&
      isPathSeparator(path.codeUnitAt(0), windows: true) &&
      isPathSeparator(path.codeUnitAt(1), windows: true)) {
    return true; // UNC.
  }
  return root == 3; // C:\
}

/// [path] with platform separators, without `.` segments, empty segments
/// or trailing separators, and with `..` collapsed where possible (never
/// above the root). A Windows drive letter is upper-cased. Returns `.` for
/// an empty relative result.
String normalizePath(String path, {bool? windows}) {
  final win = _isWindows(windows);
  final sep = win ? r'\' : '/';
  final rootLen = rootLength(path, windows: win);
  var root = path.substring(0, rootLen);
  if (win) {
    root = root.replaceAll('/', r'\');
    if (rootLen >= 2 && root.codeUnitAt(1) == _colon) root = root[0].toUpperCase() + root.substring(1);
  }
  final segments = <String>[];
  final rest = path.substring(rootLen);
  for (final s in rest.split(win ? RegExp(r'[\\/]') : RegExp('/'))) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (segments.isNotEmpty && segments.last != '..') {
        segments.removeLast();
      } else if (root.isEmpty) {
        segments.add(s); // Relative path going up: keep.
      }
      // At the root: `/..` is `/`.
      continue;
    }
    segments.add(s);
  }
  final body = segments.join(sep);
  if (root.isEmpty) return body.isEmpty ? '.' : body;
  if (body.isEmpty) return root;
  // A UNC root without its trailing separator (`\\server\share`).
  final needsSep = !isPathSeparator(root.codeUnitAt(root.length - 1), windows: win) &&
      !(win && rootLen == 2 && root.codeUnitAt(1) == _colon);
  return needsSep ? '$root$sep$body' : '$root$body';
}

/// Joins [base] and [path] and normalizes the result. An absolute [path]
/// replaces [base]; on Windows a rooted [path] (`\x`) keeps the drive or
/// UNC share of [base].
String joinPath(String base, String path, {bool? windows}) {
  final win = _isWindows(windows);
  if (isAbsolutePath(path, windows: win)) return normalizePath(path, windows: win);
  final root = rootLength(path, windows: win);
  if (win && root == 1) {
    // Rooted without a drive: on the drive (or share) of base.
    final baseRoot = rootLength(base, windows: true);
    final drive =
        baseRoot == 3 || baseRoot == 2 ? base.substring(0, 2) : _stripTrailingSeparator(base.substring(0, baseRoot));
    return normalizePath('$drive$path', windows: true);
  }
  if (win && root == 2) {
    // Drive-relative (`C:x`): relative to base only when base is on that drive.
    final sameDrive = rootLength(base, windows: true) >= 2 &&
        base.substring(0, 2).toUpperCase() == path.substring(0, 2).toUpperCase();
    return normalizePath(sameDrive ? '$base\\${path.substring(2)}' : '${path.substring(0, 2)}\\${path.substring(2)}',
        windows: true);
  }
  return normalizePath('$base${win ? r'\' : '/'}$path', windows: win);
}

/// The directory in which ngx keeps what the projects of the user share: the
/// `NGX_CACHE_DIR` of [environment], or `ngx` in the cache directory of the
/// system. Null when the environment tells neither.
String? userCacheDirectory({Map<String, String>? environment, String? operatingSystem}) {
  final env = environment ?? Platform.environment;
  final os = operatingSystem ?? Platform.operatingSystem;
  final windows = os == 'windows';
  // A relative path would depend on the directory the command runs in.
  String? directory(String variable) => switch (env[variable]) {
        final path? when isAbsolutePath(path, windows: windows) => path,
        _ => null,
      };
  if (directory('NGX_CACHE_DIR') case final path?) return normalizePath(path, windows: windows);
  final base = switch (os) {
    'windows' => directory('LOCALAPPDATA'),
    'macos' => switch (directory('HOME')) { final home? => joinPath(home, 'Library/Caches', windows: false), _ => null },
    _ => directory('XDG_CACHE_HOME') ??
        switch (directory('HOME')) { final home? => joinPath(home, '.cache', windows: false), _ => null },
  };
  return base == null ? null : joinPath(base, 'ngx', windows: windows);
}

String _stripTrailingSeparator(String s) =>
    s.isNotEmpty && isPathSeparator(s.codeUnitAt(s.length - 1), windows: true) ? s.substring(0, s.length - 1) : s;

/// [path] made absolute against [from] (default: the current directory)
/// and normalized.
String absolutePath(String path, {String? from, bool? windows}) =>
    joinPath(from ?? Directory.current.path, path, windows: windows);

/// [path] relative to [dir] with `/` separators (`''` for [dir] itself), or
/// null if [path] is not inside [dir]. Both are normalized first; on Windows
/// the comparison ignores case.
String? relativePathWithin(String path, String dir, {bool? windows}) {
  final win = _isWindows(windows);
  final p = normalizePath(path, windows: win);
  final d = normalizePath(dir, windows: win);
  final sep = win ? r'\' : '/';
  if (d == '.') {
    // Relative to the current directory: any relative path not going up.
    if (rootLength(p, windows: win) > 0 || p == '..' || p.startsWith('..$sep')) return null;
    return p == '.' ? '' : _posix(p, win);
  }
  final pc = win ? p.toLowerCase() : p;
  final dc = win ? d.toLowerCase() : d;
  if (pc == dc) return '';
  final prefix = dc.endsWith(sep) ? dc : '$dc$sep';
  if (!pc.startsWith(prefix)) return null;
  return _posix(p.substring(prefix.length), win);
}

/// Whether [path] is [dir] or inside it (see [relativePathWithin]).
bool isWithinPath(String path, String dir, {bool? windows}) => relativePathWithin(path, dir, windows: windows) != null;

/// [path] with `/` separators (for URLs, URIs and display).
String toPosixPath(String path, {bool? windows}) => _posix(path, _isWindows(windows));

String _posix(String p, bool win) => win ? p.replaceAll(r'\', '/') : p;

/// Whether [path] (from a URL or another untrusted source) is relative and
/// stays inside the directory it is resolved against: no root, no `..`
/// segments and, on Windows, no drive (`C:`), alternate data stream (`:`)
/// or reserved device name (`NUL`, `COM1`, ...) in any segment.
bool isSafeRelativePath(String path, {bool? windows}) {
  final win = _isWindows(windows);
  if (path.isEmpty || rootLength(path, windows: win) > 0) return false;
  for (final s in path.split(win ? RegExp(r'[\\/]') : RegExp('/'))) {
    if (s == '..' || s.contains('\u0000')) return false;
    if (win && (s.contains(':') || _windowsDevice.hasMatch(s))) return false;
  }
  return true;
}

final RegExp _windowsDevice =
    RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9]|conin\$|conout\$)(\..*)?$', caseSensitive: false);
