// Builds the ngx DevTools Chrome extension into dist/ ("Load unpacked").
//
//   dart run tool/build.dart [--dev] [--out <dir>]
//
// Steps: `ngx build` (compiles the panel's components), `dart compile js`
// for each entry point, copies the static files and writes the icons.
// --dev compiles with -O1 and keeps the panel app's own dev-mode checks.
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/cli/build.dart';

const _entryPoints = ['background', 'content_script', 'devtools_page', 'panel'];
const _staticFiles = [
  'manifest.json',
  'devtools.html',
  'panel.html',
  'panel.css',
  'detect_ngx.js',
  'popups/supported.html',
  'popups/production.html',
  'popups/unsupported.html',
  'popups/not-angular.html',
];

Future<void> main(List<String> args) async {
  final dev = args.contains('--dev');
  final root = File.fromUri(Platform.script).parent.parent.absolute;
  final outIdx = args.indexOf('--out');
  final out = Directory(outIdx >= 0 && outIdx + 1 < args.length ? args[outIdx + 1] : '${root.path}/dist').absolute;

  stdout.writeln('ngx_devtools: compiling templates');
  final stats = Builder(BuildOptions(root: Directory(root.path), verbose: false)).build();
  stdout.writeln(stats);
  if (stats.errors > 0) {
    exitCode = 1;
    return;
  }

  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);

  for (final entry in _entryPoints) {
    stdout.writeln('ngx_devtools: dart compile js web/$entry.dart');
    final r = await Process.run(
      Platform.resolvedExecutable,
      [
        'compile',
        'js',
        dev ? '-O1' : '-O2',
        // The panel is an ngx_next app itself: release mode unless --dev, and
        // never install the in-app DevTools backend into DevTools.
        if (!dev) '-Dngx.prod=true',
        '-Dngx.devtools=false',
        '--no-source-maps',
        '-o',
        '${out.path}/$entry.dart.js',
        'web/$entry.dart',
      ],
      workingDirectory: root.path,
    );
    if (r.exitCode != 0) {
      stderr
        ..write(r.stdout)
        ..write(r.stderr);
      exitCode = r.exitCode;
      return;
    }
    // dart2js also writes a .deps file next to the output.
    final deps = File('${out.path}/$entry.dart.js.deps');
    if (deps.existsSync()) deps.deleteSync();
  }

  for (final f in _staticFiles) {
    final target = File('${out.path}/$f');
    target.parent.createSync(recursive: true);
    File('${root.path}/web/$f').copySync(target.path);
  }

  final assets = Directory('${out.path}/assets')..createSync();
  for (final size in [16, 48, 128]) {
    File('${assets.path}/icon$size.png').writeAsBytesSync(iconPng(size, color: const [0xc3, 0x00, 0x2f]));
    File('${assets.path}/icon-bw$size.png').writeAsBytesSync(iconPng(size, color: const [0x80, 0x80, 0x80]));
  }

  stdout.writeln('ngx_devtools: extension written to ${out.path}');
  stdout.writeln('Load it from chrome://extensions (Developer mode > Load unpacked).');
}

/// A [size]x[size] RGBA PNG: a filled hexagon (the Angular-ish shield
/// silhouette) in [color] on a transparent background.
Uint8List iconPng(int size, {required List<int> color}) {
  final raw = BytesBuilder();
  final c = size / 2;
  final r = size * 0.46;
  for (var y = 0; y < size; y++) {
    raw.addByte(0); // filter: none
    for (var x = 0; x < size; x++) {
      final dx = (x + 0.5 - c).abs();
      final dy = (y + 0.5 - c).abs();
      // Regular hexagon with flat left/right sides.
      final inside = dy <= r * 0.866 && dx <= r - dy / 1.732;
      raw.add(inside ? [color[0], color[1], color[2], 255] : const [0, 0, 0, 0]);
    }
  }
  final png = BytesBuilder()..add(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  void chunk(String type, List<int> data) {
    final typeBytes = type.codeUnits;
    png
      ..add(_u32(data.length))
      ..add(typeBytes)
      ..add(data)
      ..add(_u32(_crc32([...typeBytes, ...data])));
  }

  chunk('IHDR', [..._u32(size), ..._u32(size), 8, 6, 0, 0, 0]);
  chunk('IDAT', ZLibEncoder().convert(raw.takeBytes()));
  chunk('IEND', const []);
  return png.takeBytes();
}

List<int> _u32(int v) => [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc ^= b;
    for (var k = 0; k < 8; k++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}
