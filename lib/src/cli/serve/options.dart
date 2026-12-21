// Command line options of `ngx serve` (no dependency on package:args).

const String serveUsage = '''
Usage: ngx serve [options]

Builds the app, serves it with live reload and rebuilds on changes.

Options:
  --root <dir>         Package root (default: current directory).
  --port <n>           HTTP port (default: 4200; 0 picks a free port).
  --host <name>        Host to bind (default: localhost).
  --web-dir <dir>      Directory served as / (default: web).
  --entry <file>       Web entrypoint (default: <web-dir>/main.dart).
  --ssr <file>         Server entrypoint for SSR in dev (e.g. bin/server.dart).
                       It runs in a child VM and must listen on \$PORT. With
                       "server" in ngx.json, it gets the manifests of the
                       server engine (package:ngx_next/ssr_io.dart). Without
                       --ssr, the "ssr" entry of ngx.json is served, and with
                       "server" and "prerender" or "outputMode", the pages are
                       rendered by the engine (as `ng serve` does).
  --no-ssr             Serve the application without SSR.
  --compiler <name>    ddc (default; incremental), dart2js, dart2wasm or
                       dartforge (experimental; incremental).
  --dartforge <file>   The dartforge executable (default: \$DARTFORGE, or the
                       one on the PATH).
  -O <level>           Optimization level for dart2js (default 1) and
                       dart2wasm (default 0).
  --proxy-config <file>
                       Proxy configuration (JSON, as for `ng serve`) that
                       forwards requests to back ends.
  --ssl                Serve over HTTPS.
  --ssl-cert <file>    Certificate (PEM) for --ssl (default: a self-signed
                       one, generated in .dart_tool/ngx/ssl).
  --ssl-key <file>     Private key (PEM) of --ssl-cert.
  -D<name>=<value>     Define a constant of String.fromEnvironment; repeat for
                       more.
  --open               Open the browser.
  --dart-sdk <dir>     Dart SDK to compile with (default: the running one).
  --inline-style-language <css|scss|sass|less>
                       Language of inline component styles (default: css,
                       or ngx.json's inlineStyleLanguage).
  --style-include-path <dir>
                       Extra Sass and Less load path; repeat for more (default:
                       ngx.json's stylePreprocessorOptions.includePaths).
  -c, --configuration <name>[,<name>...]
                       ngx.json configurations to apply, in order (default:
                       development: stylesheet source maps, no minification).
  --[no-]optimization  Minify stylesheets (optimization.styles).
  --[no-]source-map    Generate stylesheet source maps (sourceMap.styles).
  -v, --verbose        Verbose output.
''';

class UsageException implements Exception {
  UsageException(this.message);
  final String message;
  @override
  String toString() => message;
}

enum WebCompilerKind { ddc, dart2js, dart2wasm, dartforge }

class ServeOptions {
  String root = '.';
  int? port;
  String? host;
  String webDir = 'web';
  String? entry;
  String? ssr;

  /// `--no-ssr`: no SSR, whatever ngx.json says.
  bool noSsr = false;
  WebCompilerKind compiler = WebCompilerKind.ddc;
  String? dartforge;
  int? optimizationLevel;
  bool? open;
  String? proxyConfig;
  bool? ssl;
  String? sslCert;
  String? sslKey;
  String? dartSdk;
  bool verbose = false;
  bool help = false;
  String? inlineStyleLanguage;
  final List<String> styleIncludePaths = [];
  final List<String> configurations = [];
  final Map<String, String> environment = {};
  bool? optimization;
  bool? sourceMap;

  static ServeOptions parse(List<String> args) {
    final o = ServeOptions();
    for (var i = 0; i < args.length; i++) {
      var arg = args[i];
      String? inline;
      if (arg.startsWith('--') && arg.contains('=')) {
        inline = arg.substring(arg.indexOf('=') + 1);
        arg = arg.substring(0, arg.indexOf('='));
      } else if (arg.startsWith('-O') && arg.length > 2) {
        inline = arg.substring(2);
        arg = '-O';
      } else if (arg.startsWith('-D') && arg.length > 2) {
        inline = arg.substring(2);
        arg = '-D';
      }
      String value() {
        if (inline != null) return inline;
        if (i + 1 >= args.length) throw UsageException('Missing value for $arg.');
        return args[++i];
      }

      switch (arg) {
        case '--root':
          o.root = value();
        case '--port':
        case '-p':
          final v = value();
          final p = int.tryParse(v);
          if (p == null || p < 0 || p > 65535) throw UsageException('Invalid port "$v".');
          o.port = p;
        case '--host':
          o.host = value();
        case '--web-dir':
          o.webDir = value();
        case '--entry':
          o.entry = value();
        case '--ssr':
          o.ssr = value();
        case '--no-ssr':
          o.noSsr = true;
        case '--compiler':
          final v = value();
          o.compiler = switch (v) {
            'ddc' || 'dartdevc' => WebCompilerKind.ddc,
            'dart2js' || 'js' => WebCompilerKind.dart2js,
            'dart2wasm' || 'wasm' => WebCompilerKind.dart2wasm,
            'dartforge' => WebCompilerKind.dartforge,
            _ => throw UsageException('Unknown compiler "$v" (expected ddc, dart2js, dart2wasm or dartforge).'),
          };
        case '--dartforge':
          o.dartforge = value();
        case '-O':
        case '--optimization-level':
          final v = value();
          final level = int.tryParse(v);
          if (level == null || level < 0 || level > 4) throw UsageException('Invalid optimization level "$v" (0-4).');
          o.optimizationLevel = level;
        case '--open':
        case '-o':
          o.open = true;
        case '--proxy-config':
          o.proxyConfig = value();
        case '--ssl':
          o.ssl = inline == null || inline == 'true';
        case '--no-ssl':
          o.ssl = false;
        case '--ssl-cert':
          o.sslCert = value();
        case '--ssl-key':
          o.sslKey = value();
        case '--dart-sdk':
          o.dartSdk = value();
        case '--inline-style-language':
          o.inlineStyleLanguage = value();
        case '--style-include-path':
          o.styleIncludePaths.add(value());
        case '-c':
        case '--configuration':
          o.configurations.add(value());
        case '-D':
        case '--define':
          final v = value();
          final eq = v.indexOf('=');
          if (eq <= 0) throw UsageException('-D expects <name>=<value>, got "$v".');
          o.environment[v.substring(0, eq)] = v.substring(eq + 1);
        case '--optimization':
          o.optimization = true;
        case '--no-optimization':
          o.optimization = false;
        case '--source-map':
          o.sourceMap = true;
        case '--no-source-map':
          o.sourceMap = false;
        case '-v':
        case '--verbose':
          o.verbose = true;
        case '-h':
        case '--help':
          o.help = true;
        default:
          throw UsageException('Unknown option "${args[i]}".');
      }
    }
    return o;
  }
}
