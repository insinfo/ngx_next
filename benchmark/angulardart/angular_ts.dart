// Angular (TypeScript) side of the AngularDart comparison: npm installs in
// the work directory (never in the repository) and the production build of
// benchmark/angulardart/angular_app with the Angular CLI.
//
// Needs `node` and `npm` on the PATH; without them the Angular columns are
// skipped with a message.
import 'dart:convert';
import 'dart:io';

/// Major Angular version of the comparison.
const String angularMajor = '22';

/// `node --version`, or null when Node.js is not on the PATH.
Future<String?> nodeVersion() async {
  try {
    final r = await Process.run('node', ['--version']);
    return r.exitCode == 0 ? (r.stdout as String).trim() : null;
  } on ProcessException {
    return null;
  }
}

/// `package.json` of an Angular [angularMajor] project with the CLI's
/// application builder (esbuild) and `ngc`.
String angularPackageJson(String name) => const JsonEncoder.withIndent('  ').convert({
      'name': name,
      'private': true,
      'dependencies': {
        '@angular/core': '^$angularMajor.0.0',
        '@angular/common': '^$angularMajor.0.0',
        '@angular/compiler': '^$angularMajor.0.0',
        '@angular/platform-browser': '^$angularMajor.0.0',
        'rxjs': '^7.8.0',
        'tslib': '^2.6.0',
      },
      'devDependencies': {
        '@angular/build': '^$angularMajor.0.0',
        '@angular/cli': '^$angularMajor.0.0',
        '@angular/compiler-cli': '^$angularMajor.0.0',
        'typescript': '*',
      },
    });

/// Runs `npm install` in [dir] unless its `package.json` is unchanged since
/// the last install.
Future<void> npmInstall(Directory dir, String packageJson) async {
  final manifest = File('${dir.path}/package.json');
  final installed = File('${dir.path}/node_modules/.bench-package.json');
  manifest.writeAsStringSync(packageJson);
  if (installed.existsSync() && installed.readAsStringSync() == packageJson) return;
  final r = await Process.run(Platform.isWindows ? 'npm.cmd' : 'npm', ['install', '--no-audit', '--no-fund'],
      workingDirectory: dir.path);
  if (r.exitCode != 0) throw StateError('npm install failed in ${dir.path}:\n${r.stdout}\n${r.stderr}');
  installed.writeAsStringSync(packageJson);
}

/// Version of the installed npm package [name] under [dir].
String installedVersion(Directory dir, String name) =>
    (jsonDecode(File('${dir.path}/node_modules/$name/package.json').readAsStringSync())
        as Map<String, Object?>)['version']! as String;

/// The JavaScript file of the `ngc` bin of @angular/compiler-cli under [dir].
String ngcEntryPoint(Directory dir) {
  final pkgDir = '${dir.path}/node_modules/@angular/compiler-cli';
  final pkg = jsonDecode(File('$pkgDir/package.json').readAsStringSync()) as Map<String, Object?>;
  final bin = pkg['bin'];
  final ngc = bin is Map<String, Object?> ? bin['ngc'] : null;
  if (ngc is! String) throw StateError('@angular/compiler-cli has no ngc bin');
  return '$pkgDir/$ngc';
}

/// Writes benchmark/angulardart/angular_app as an Angular CLI project in
/// [work], installs it and builds it for production (application builder,
/// optimization on, no output hashing). Returns the directory of the
/// browser bundle, or null (after logging why) without Node.js.
Future<Directory?> buildAngularApp(Directory root, Directory work, void Function(String) log) async {
  final node = await nodeVersion();
  if (node == null) {
    log('angular: skipped (node and npm must be on the PATH)');
    return null;
  }
  final app = Directory('${work.path}/angular_runtime')..createSync(recursive: true);
  final src = Directory('${root.path}/benchmark/angulardart/angular_app/src');
  for (final file in src.listSync().whereType<File>()) {
    File('${app.path}/src/${file.uri.pathSegments.last}')
      ..createSync(recursive: true)
      ..writeAsStringSync(file.readAsStringSync());
  }
  await npmInstall(app, angularPackageJson('angular-runtime-bench'));
  File('${app.path}/tsconfig.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
    'compileOnSave': false,
    'compilerOptions': {
      'strict': true,
      'noImplicitOverride': true,
      'skipLibCheck': true,
      'isolatedModules': true,
      'experimentalDecorators': true,
      'importHelpers': true,
      'target': 'ES2022',
      'module': 'preserve',
      'moduleResolution': 'bundler',
      'lib': ['ES2022', 'dom'],
    },
    'angularCompilerOptions': {'strictTemplates': true, 'strictInjectionParameters': true},
    'files': ['src/main.ts'],
  }));
  File('${app.path}/angular.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
    'version': 1,
    'cli': {'analytics': false},
    'newProjectRoot': 'projects',
    'projects': {
      'bench': {
        'projectType': 'application',
        'root': '',
        'sourceRoot': 'src',
        'architect': {
          'build': {
            'builder': '@angular/build:application',
            'options': {
              'browser': 'src/main.ts',
              'index': 'src/index.html',
              'tsConfig': 'tsconfig.json',
              'outputPath': 'dist',
              'optimization': true,
              'outputHashing': 'none',
              'sourceMap': false,
              'extractLicenses': false,
              'namedChunks': false,
            },
          },
        },
      },
    },
  }));
  final dist = Directory('${app.path}/dist');
  if (dist.existsSync()) dist.deleteSync(recursive: true);
  final r = await Process.run('node', ['node_modules/@angular/cli/bin/ng.js', 'build'],
      workingDirectory: app.path, environment: {'NG_CLI_ANALYTICS': 'false'});
  if (r.exitCode != 0) throw StateError('ng build failed:\n${r.stdout}\n${r.stderr}');
  log('angular: Node $node, @angular/core ${installedVersion(app, '@angular/core')}, '
      '@angular/build ${installedVersion(app, '@angular/build')}, TypeScript ${installedVersion(app, 'typescript')}');
  return Directory('${dist.path}/browser');
}
