// `ngx new <name>`: scaffolds a minimal ngx_next application.
import 'dart:io';
import 'dart:isolate';

import 'paths.dart';
import 'serve/processes.dart' show runTool;

const String newUsage = '''
Usage: ngx new <name> [options]

Creates a minimal ngx_next app in ./<name>.

Options:
  --path <dir>      Depend on ngx_next at this local path
                    (default: the ngx_next package running this command).
  --git <url>       Depend on ngx_next from this git repository instead.
  --ref <ref>       Git branch, tag or commit (with --git).
  --dir <dir>       Parent directory (default: current directory).
  --force           Write into an existing non-empty directory.
  --style <css|scss|sass|less>
                    Stylesheet language (default: css). With the others the
                    app uses web/styles.<ext> and lib/app.<ext>, and ngx.json
                    sets inlineStyleLanguage (like `ng new --style`).
                    ngx.json has "browser": `ngx build` writes the application
                    ready to publish in dist/<name>/browser, as `ng build` does.
  --no-pub          Do not run `dart pub get`.
''';

const Set<String> _reserved = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', 'const', 'continue',
  'covariant', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum', 'export', 'extends', 'extension',
  'external', 'factory', 'false', 'final', 'finally', 'for', 'function', 'get', 'hide', 'if', 'implements',
  'import', 'in', 'interface', 'is', 'late', 'library', 'mixin', 'new', 'null', 'of', 'on', 'operator',
  'part', 'required', 'rethrow', 'return', 'sealed', 'set', 'show', 'static', 'super', 'switch', 'sync',
  'this', 'throw', 'true', 'try', 'type', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield',
  'ngx_next',
};

class NewProjectOptions {
  NewProjectOptions(
      {required this.name,
      this.path,
      this.git,
      this.ref,
      this.parent = '.',
      this.force = false,
      this.pubGet = true,
      this.style = 'css'})
      : assert(_styles.contains(style));

  static const List<String> _styles = ['css', 'scss', 'sass', 'less'];
  final String name;
  final String? path;
  final String? git;
  final String? ref;
  final String parent;
  final bool force;
  final bool pubGet;

  /// Stylesheet language: `css`, `scss`, `sass` or `less`.
  final String style;
}

Future<int> runNew(List<String> args) async {
  String? name;
  String? path;
  String? git;
  String? ref;
  var parent = '.';
  var force = false;
  var pub = true;
  var style = 'css';
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    String value() {
      if (i + 1 >= args.length) throw FormatException('Missing value for $a.');
      return args[++i];
    }

    try {
      switch (a) {
        case '--path':
          path = value();
        case '--git':
          git = value();
        case '--ref':
          ref = value();
        case '--dir':
          parent = value();
        case '--force':
          force = true;
        case '--no-pub':
          pub = false;
        case '--style':
          style = value();
          if (!NewProjectOptions._styles.contains(style)) {
            throw FormatException('--style must be css, scss, sass or less, got "$style".');
          }
        case '-h':
        case '--help':
          stdout.write(newUsage);
          return 0;
        default:
          if (a.startsWith('-') || name != null) {
            stderr.write('Unexpected argument "$a".\n\n$newUsage');
            return 64;
          }
          name = a;
      }
    } on FormatException catch (e) {
      stderr.write('${e.message}\n\n$newUsage');
      return 64;
    }
  }
  if (name == null) {
    stderr.write('Missing project name.\n\n$newUsage');
    return 64;
  }
  if (path != null && git != null) {
    stderr.writeln('ngx new: use either --path or --git, not both.');
    return 64;
  }
  if (path == null && git == null) {
    path = await _runningPackageRoot();
    if (path == null) {
      stderr.writeln('ngx new: cannot locate the ngx_next package; pass --path <dir> or --git <url>.');
      return 64;
    }
  }
  try {
    final dir = createProject(NewProjectOptions(
        name: name, path: path, git: git, ref: ref, parent: parent, force: force, pubGet: pub, style: style));
    stdout.writeln('ngx new: created ${dir.path}');
    if (pub) {
      stdout.writeln('ngx new: running dart pub get...');
      final r = await runTool(Platform.resolvedExecutable, ['pub', 'get'], workingDirectory: dir.path);
      stdout.write(r.stdout);
      stderr.write(r.stderr);
      if (r.exitCode != 0) return r.exitCode;
    }
    stdout
      ..writeln('')
      ..writeln('Next steps:')
      ..writeln('  cd ${dir.path}')
      ..writeln('  ngx serve            # or: ngx serve --ssr bin/server.dart');
    return 0;
  } on ArgumentError catch (e) {
    stderr.writeln('ngx new: ${e.message}');
    return 64;
  } on FileSystemException catch (e) {
    stderr.writeln('ngx new: $e');
    return 1;
  }
}

/// Root of the ngx_next package that runs this code (null in an AOT
/// executable, where package URIs cannot be resolved).
Future<String?> _runningPackageRoot() async {
  final lib = await Isolate.resolvePackageUri(Uri.parse('package:ngx_next/core.dart'));
  if (lib == null || lib.scheme != 'file') return null;
  return File.fromUri(lib).parent.parent.path;
}

/// Writes the project files and returns the project directory.
Directory createProject(NewProjectOptions o) {
  final name = o.name;
  if (!RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(name) || _reserved.contains(name)) {
    throw ArgumentError('"$name" is not a valid package name (lowercase letters, digits and _, not a keyword).');
  }
  final parent = Directory(o.parent).absolute.uri.normalizePath();
  final dir = Directory(parent.resolve(name).toFilePath());
  if (dir.existsSync() && dir.listSync().isNotEmpty && !o.force) {
    throw ArgumentError('${dir.path} already exists and is not empty (use --force).');
  }
  final String dependency;
  if (o.git != null) {
    dependency = [
      '  ngx_next:',
      '    git:',
      '      url: ${o.git}',
      if (o.ref != null) '      ref: ${o.ref}',
    ].join('\n');
  } else {
    // Absolute (a Windows path rooted without a drive, `\src`, gets the
    // current drive) and with `/` separators, which pub accepts on every
    // platform and which need no escaping in YAML.
    final p = toPosixPath(absolutePath(o.path!));
    dependency = '  ngx_next:\n    path: ${_yamlString(p)}';
  }
  final style = o.style;
  final preprocessed = style != 'css';
  final files = <String, String>{
    'pubspec.yaml': '''
name: $name
description: An ngx_next application.
publish_to: none
version: 0.1.0

environment:
  sdk: '>=3.6.0 <4.0.0'

dependencies:
$dependency
  web: ^1.1.0
''',
    '.gitignore': '''
.dart_tool/
build/
# The application output of ngx build
/dist
*.ngx.dart
# Files referenced by stylesheets, copied by ngx build
web/media/*-[A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7].*
${preprocessed ? '# Compiled by ngx build from web/styles.$style\nweb/styles.css\n' : ''}''',
    // The application, as the `browser` of the angular.json of `ng new`.
    'ngx.json': preprocessed
        ? '''
{
  "browser": "web/main.dart",
  "inlineStyleLanguage": "$style"
}
'''
        : '''
{
  "browser": "web/main.dart"
}
''',
    'analysis_options.yaml': '''
analyzer:
  exclude:
    - '**/*.ngx.dart'
''',
    'web/index.html': '''
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>$name</title>
  <link rel="stylesheet" href="styles.css">
  <script defer src="main.dart.js"></script>
</head>
<body>
  <app-root></app-root>
</body>
</html>
''',
    if (style == 'css')
      'web/styles.css': '''
body {
  font-family: system-ui, sans-serif;
  margin: 2rem;
}
''',
    if (style == 'scss')
      'web/styles.scss': '''
// Global styles, compiled to styles.css (linked by index.html).
\$font-stack: system-ui, sans-serif;

body {
  font-family: \$font-stack;
  margin: 2rem;
}
''',
    if (style == 'sass')
      'web/styles.sass': '''
// Global styles, compiled to styles.css (linked by index.html).
\$font-stack: system-ui, sans-serif

body
  font-family: \$font-stack
  margin: 2rem
''',
    if (style == 'less')
      'web/styles.less': '''
// Global styles, compiled to styles.css (linked by index.html).
@font-stack: system-ui, sans-serif;

body {
  font-family: @font-stack;
  margin: 2rem;
}
''',
    if (style == 'scss')
      'lib/app.scss': '''
\$brand: #c3002f;

h1 {
  color: \$brand;
}
''',
    if (style == 'sass')
      'lib/app.sass': '''
\$brand: #c3002f

h1
  color: \$brand
''',
    if (style == 'less')
      'lib/app.less': '''
@brand: #c3002f;

h1 {
  color: @brand;
}
''',
    'web/main.dart': '''
import 'package:ngx_next/browser.dart';
import 'package:$name/app.ngx.dart';

void main() => bootstrapApplication(AppNgDef);
''',
    'lib/app.dart': '''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: \'\'\'
    <h1>{{ title }}</h1>
    <button (click)="increment()">Clicked {{ count() }} times</button>
  \'\'\',
  ${preprocessed ? "styleUrl: 'app.$style'," : "styles: ['h1 { color: #c3002f; }'],"}
)
class App {
  final title = 'Welcome to $name!';
  final count = signal(0);

  void increment() => count.update((c) => c + 1);
}
''',
    'bin/server.dart': '''
// Server-side rendering. In development `ngx serve --ssr bin/server.dart`
// runs this file and proxies page requests to it (it sets PORT and HOST).
import 'dart:io';

import 'package:ngx_next/server.dart';
import 'package:$name/app.ngx.dart';

Future<void> main() async {
  final host = Platform.environment['HOST'] ?? 'localhost';
  final port = int.parse(Platform.environment['PORT'] ?? '4000');
  final dev = Platform.environment['NGX_DEV'] == 'true';
  final indexFile = File('web/index.html');
  var document = indexFile.readAsStringSync();
  final criticalCss = dev ? null : CriticalCss({'styles.css': File('web/styles.css').readAsStringSync()});

  final server = await HttpServer.bind(host, port);
  stdout.writeln('SSR server listening on http://\$host:\${server.port}');
  await for (final request in server) {
    final response = request.response;
    try {
      // In development, pick up edits of index.html without a restart.
      if (dev) document = indexFile.readAsStringSync();
      var html = await renderApplication(AppNgDef, document: document, url: request.uri.toString());
      if (criticalCss != null) html = criticalCss.inline(html);
      response.headers.contentType = ContentType.html;
      response.write(html);
    } catch (e, st) {
      stderr.writeln('SSR failed for \${request.uri}: \$e\\n\$st');
      response.statusCode = HttpStatus.internalServerError;
    }
    await response.close();
  }
}
''',
    'README.md': '''
# $name

An ngx_next application.

```sh
ngx serve                          # dev server with live reload
ngx serve --ssr bin/server.dart    # ... with server-side rendering
ngx build                          # the application, ready to publish, in dist/$name/browser
ngx build -c development           # ... with source maps, without minification
ngx build --codegen-only           # only generate the *.ngx.dart files
```
''',
  };
  for (final e in files.entries) {
    final f = File(joinPath(dir.path, e.key));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(e.value);
  }
  return dir;
}

String _yamlString(String s) => "'${s.replaceAll("'", "''")}'";
