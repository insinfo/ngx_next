import 'dart:convert';
import 'dart:io';

class AngularBuild {
  AngularBuild(this.dir, this.elapsed, this.bytes, this.version);

  /// The browser output (`dist/<app>/browser`).
  final Directory dir;
  final Duration elapsed;
  final int bytes;

  /// The installed `@angular/core` version.
  final String version;
}

/// Builds `e2e/angular_ref/<app>` (the Angular version of `e2e/apps/<app>`)
/// with the Angular CLI in `<work>/<app>`, outside the repository:
///
/// 1. copies the reference app there, with the Sass stylesheets of the
///    ngx_next app (`lib/**.scss`, `web/*.scss`) at the same relative paths,
///    so both apps use the very same stylesheets;
/// 2. `npm install` when `package.json` changed;
/// 3. `ng build` (production configuration).
///
/// Needs `node` and `npm` on the PATH.
Future<AngularBuild> buildAngularRef(Directory e2eRoot, String app, Directory work,
    {void Function(String) log = print}) async {
  final src = Directory('${e2eRoot.path}/angular_ref/$app');
  if (!src.existsSync()) throw StateError('no Angular reference app at ${src.path}');
  final dest = Directory('${work.path}/$app')..createSync(recursive: true);
  // Fresh sources (node_modules and the npm stamp are kept).
  for (final e in dest.listSync()) {
    final name = e.path.split('/').last;
    if (name == 'node_modules' || name == 'package-lock.json' || name == '.npm-installed') continue;
    e.deleteSync(recursive: true);
  }
  void copyTree(Directory from, String to, bool Function(String rel) include) {
    for (final f in from.listSync(recursive: true).whereType<File>()) {
      final rel = f.path.substring(from.path.length + 1);
      if (rel.startsWith('node_modules/') || !include(rel)) continue;
      f.copySync((File('$to/$rel')..parent.createSync(recursive: true)).path);
    }
  }

  copyTree(src, dest.path, (_) => true);
  final ngxApp = Directory('${e2eRoot.path}/apps/$app');
  for (final sub in ['lib', 'web']) {
    final d = Directory('${ngxApp.path}/$sub');
    if (d.existsSync()) copyTree(d, '${dest.path}/$sub', (rel) => rel.endsWith('.scss') || rel.endsWith('.sass'));
  }

  final packageJson = File('${src.path}/package.json').readAsStringSync();
  final stamp = File('${dest.path}/.npm-installed');
  if (!stamp.existsSync() || stamp.readAsStringSync() != packageJson ||
      !Directory('${dest.path}/node_modules/@angular/core').existsSync()) {
    log('  angular: npm install in ${dest.path}');
    final r = await Process.run('npm', ['install', '--no-audit', '--no-fund', '--loglevel=error'],
        workingDirectory: dest.path, runInShell: Platform.isWindows);
    if (r.exitCode != 0) throw StateError('npm install failed:\n${r.stdout}\n${r.stderr}');
    stamp.writeAsStringSync(packageJson);
  }
  final sw = Stopwatch()..start();
  final r = await Process.run('node', ['node_modules/@angular/cli/bin/ng.js', 'build', '--configuration', 'production'],
      workingDirectory: dest.path, environment: {'NG_CLI_ANALYTICS': 'false'});
  if (r.exitCode != 0) throw StateError('ng build failed:\n${r.stdout}\n${r.stderr}');
  final elapsed = sw.elapsed;
  final out = Directory('${dest.path}/dist/$app/browser');
  var bytes = 0;
  for (final f in out.listSync().whereType<File>()) {
    if (f.path.endsWith('.js')) bytes += f.lengthSync();
  }
  final version = (jsonDecode(File('${dest.path}/node_modules/@angular/core/package.json').readAsStringSync())
      as Map<String, Object?>)['version']! as String;
  return AngularBuild(out, elapsed, bytes, version);
}
