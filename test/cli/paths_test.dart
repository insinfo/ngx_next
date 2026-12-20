import 'package:ngx_next/src/cli/paths.dart';
import 'package:test/test.dart';

void main() {
  test('userCacheDirectory', () {
    String? dir(String os, Map<String, String> environment) =>
        userCacheDirectory(operatingSystem: os, environment: environment);

    expect(dir('macos', {'HOME': '/Users/a'}), '/Users/a/Library/Caches/ngx');
    expect(dir('linux', {'HOME': '/home/a'}), '/home/a/.cache/ngx');
    expect(dir('linux', {'HOME': '/home/a', 'XDG_CACHE_HOME': '/c'}), '/c/ngx');
    expect(dir('linux', {'HOME': '/home/a', 'XDG_CACHE_HOME': 'relative'}), '/home/a/.cache/ngx');
    expect(dir('windows', {'LOCALAPPDATA': r'C:\Users\a\AppData\Local'}), r'C:\Users\a\AppData\Local\ngx');
    expect(dir('windows', {'HOME': '/home/a'}), isNull);
    expect(dir('linux', {}), isNull);
    expect(dir('linux', {'HOME': '/home/a', 'NGX_CACHE_DIR': '/x/../y'}), '/y');
    expect(dir('linux', {'HOME': '/home/a', 'NGX_CACHE_DIR': ''}), '/home/a/.cache/ngx');
  });

  group('POSIX', () {
    String norm(String p) => normalizePath(p, windows: false);

    test('normalizePath', () {
      expect(norm('/a/./b//c/'), '/a/b/c');
      expect(norm('/a/b/../c'), '/a/c');
      expect(norm('/..'), '/');
      expect(norm('a/../..'), '..');
      expect(norm(''), '.');
      expect(norm(r'a\b'), r'a\b', reason: 'a backslash is a file name character');
    });

    test('isAbsolutePath / joinPath / absolutePath', () {
      expect(isAbsolutePath('/x', windows: false), isTrue);
      expect(isAbsolutePath('x', windows: false), isFalse);
      expect(isAbsolutePath(r'C:\x', windows: false), isFalse);
      expect(joinPath('/r', 'web/main.dart', windows: false), '/r/web/main.dart');
      expect(joinPath('/r', '/abs', windows: false), '/abs');
      expect(absolutePath('../x/', from: '/r/s', windows: false), '/r/x');
    });

    test('relativePathWithin', () {
      expect(relativePathWithin('/r/lib/a.dart', '/r', windows: false), 'lib/a.dart');
      expect(relativePathWithin('/r/lib/a.dart', '/r/', windows: false), 'lib/a.dart');
      expect(relativePathWithin('/r', '/r', windows: false), '');
      expect(relativePathWithin('/rx/a.dart', '/r', windows: false), isNull);
      expect(relativePathWithin('/R/a.dart', '/r', windows: false), isNull, reason: 'case-sensitive');
      expect(relativePathWithin('/r/../etc/x', '/r', windows: false), isNull);
    });

    test('isSafeRelativePath', () {
      expect(isSafeRelativePath('packages/app/a.dart', windows: false), isTrue);
      expect(isSafeRelativePath('a/../../x', windows: false), isFalse);
      expect(isSafeRelativePath('/etc/passwd', windows: false), isFalse);
      expect(isSafeRelativePath('', windows: false), isFalse);
      expect(isSafeRelativePath('con/a:b', windows: false), isTrue);
    });
  });

  group('Windows', () {
    String norm(String p) => normalizePath(p, windows: true);

    test('normalizePath', () {
      expect(norm(r'c:/work\app/./lib//a.dart'), r'C:\work\app\lib\a.dart');
      expect(norm(r'C:\a\..\..\b'), r'C:\b');
      expect(norm('C:/'), r'C:\');
      expect(norm('/src/ngx_next/'), r'\src\ngx_next');
      expect(norm(r'\\server\share\dir\..\x'), r'\\server\share\x');
      expect(norm(r'//server/share'), r'\\server\share');
      expect(norm(r'\\?\C:\long\path'), r'\\?\C:\long\path');
      expect(norm('C:rel/x'), r'C:rel\x');
    });

    test('rootLength and isAbsolutePath', () {
      expect(rootLength(r'C:\x', windows: true), 3);
      expect(rootLength('C:x', windows: true), 2);
      expect(rootLength(r'\x', windows: true), 1);
      expect(rootLength(r'\\srv\share\x', windows: true), 12);
      expect(isAbsolutePath('C:/x', windows: true), isTrue);
      expect(isAbsolutePath(r'\\srv\share', windows: true), isTrue);
      expect(isAbsolutePath(r'\x', windows: true), isFalse, reason: 'rooted on the current drive');
      expect(isAbsolutePath('C:x', windows: true), isFalse, reason: 'drive-relative');
      expect(isAbsolutePath('/x', windows: false), isTrue);
    });

    test('joinPath / absolutePath', () {
      expect(joinPath(r'D:\a\ngx', '/src/ngx_next/', windows: true), r'D:\src\ngx_next');
      expect(joinPath(r'D:\a\ngx', r'web/main.dart', windows: true), r'D:\a\ngx\web\main.dart');
      expect(joinPath(r'D:\a', r'E:\b', windows: true), r'E:\b');
      expect(joinPath(r'\\srv\share\a', r'\b', windows: true), r'\\srv\share\b');
      expect(joinPath(r'D:\a', 'D:b', windows: true), r'D:\a\b');
      expect(joinPath(r'D:\a', 'E:b', windows: true), r'E:\b');
      expect(absolutePath(r'..\x', from: r'C:\r\s', windows: true), r'C:\r\x');
    });

    test('relativePathWithin ignores separator style and case', () {
      expect(relativePathWithin(r'C:\Work\App\lib\a.dart', 'c:/work/app', windows: true), 'lib/a.dart');
      expect(relativePathWithin(r'C:\work\app/lib\a.dart', r'C:\work\app\', windows: true), 'lib/a.dart');
      expect(relativePathWithin('/work/app/lib/a.dart', '/work/app', windows: true), 'lib/a.dart');
      expect(relativePathWithin(r'C:\work\apps\a.dart', r'C:\work\app', windows: true), isNull);
      expect(relativePathWithin(r'D:\work\app\a.dart', r'C:\work\app', windows: true), isNull);
      expect(isWithinPath(r'C:\work\app', r'C:\WORK\APP', windows: true), isTrue);
      expect(toPosixPath(r'C:\a\b', windows: true), 'C:/a/b');
    });

    test('isSafeRelativePath', () {
      expect(isSafeRelativePath(r'a\..\..\x', windows: true), isFalse);
      expect(isSafeRelativePath(r'C:\Windows\win.ini', windows: true), isFalse);
      expect(isSafeRelativePath('C:x', windows: true), isFalse);
      expect(isSafeRelativePath(r'\x', windows: true), isFalse);
      expect(isSafeRelativePath(r'index.html::$DATA', windows: true), isFalse);
      expect(isSafeRelativePath('nul', windows: true), isFalse);
      expect(isSafeRelativePath('a/COM1.txt', windows: true), isFalse);
      expect(isSafeRelativePath('console.js', windows: true), isTrue);
      expect(isSafeRelativePath('web/main.dart.js', windows: true), isTrue);
    });
  });
}
