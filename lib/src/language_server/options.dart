// Command line options of `ngx language-server` (the counterpart of the
// Angular server's cmdline_utils.ts).

/// Verbosity of the server log.
enum LogVerbosity {
  off,
  terse,
  normal,
  verbose;

  static LogVerbosity parse(String value) => switch (value) {
        'off' => off,
        'terse' => terse,
        'normal' => normal,
        'verbose' => verbose,
        _ => throw FormatException('Invalid log verbosity "$value" (expected off|terse|normal|verbose).'),
      };
}

const languageServerUsage = '''
Usage: ngx language-server [options]

Runs the ngx language server (Language Server Protocol over stdin/stdout).

Options:
  --logFile <path>                  Write the server log to <path>.
  --logVerbosity <level>            off|terse|normal|verbose (default: normal
                                    when --logFile is given).
  --logToConsole                    Also log to the client (window/logMessage).
  --suppressDiagnosticCodes <list>  Comma-separated diagnostic codes to hide.
  --diagnosticsDelay <ms>           Debounce delay before publishing
                                    diagnostics (default: 300).
  --includeCompletionsWithSnippetText
                                    Allow snippet completions (only used when
                                    the client supports snippets; default on).
  --noSnippetCompletions            Never send snippet completions.
  --useServerSideFileWatcher        Watch files from the server instead of
                                    registering watchers with the client.
  --dartSdk <dir>                   The Dart SDK to read the types of the dart:
                                    libraries from (default: the one running
                                    the server, DART_SDK, or that of the dart
                                    on PATH).
  --stdio                           Communicate over stdio (the default and
                                    only transport; accepted for client
                                    compatibility).
  -h, --help                        Print this help.
''';

/// Parsed `ngx language-server` options.
class LanguageServerOptions {
  const LanguageServerOptions({
    this.help = false,
    this.logFile,
    this.logVerbosity = LogVerbosity.off,
    this.logToConsole = false,
    this.suppressDiagnosticCodes = const {},
    this.diagnosticsDelay = const Duration(milliseconds: 300),
    this.snippetCompletions = true,
    this.useServerSideFileWatcher = false,
    this.dartSdk,
    this.warnings = const [],
  });

  final bool help;
  final String? logFile;
  final LogVerbosity logVerbosity;
  final bool logToConsole;
  final Set<String> suppressDiagnosticCodes;
  final Duration diagnosticsDelay;
  final bool snippetCompletions;
  final bool useServerSideFileWatcher;

  /// The directory of the Dart SDK to use; null to look for one.
  final String? dartSdk;

  /// Problems found while parsing (unknown flags), logged once the server runs.
  final List<String> warnings;

  /// Parses [args]. Accepts both `--flag value` and `--flag=value`.
  /// Throws [FormatException] for invalid values.
  static LanguageServerOptions parse(List<String> args) {
    var help = false;
    String? logFile;
    LogVerbosity? verbosity;
    var logToConsole = false;
    var suppress = <String>{};
    var delay = const Duration(milliseconds: 300);
    var snippets = true;
    var serverWatcher = false;
    String? dartSdk;
    final warnings = <String>[];

    for (var i = 0; i < args.length; i++) {
      var arg = args[i];
      String? inlineValue;
      final eq = arg.indexOf('=');
      if (arg.startsWith('--') && eq > 0) {
        inlineValue = arg.substring(eq + 1);
        arg = arg.substring(0, eq);
      }
      String value() {
        if (inlineValue != null) return inlineValue;
        if (i + 1 >= args.length) throw FormatException('Missing value for $arg.');
        return args[++i];
      }

      switch (arg) {
        case '-h' || '--help':
          help = true;
        case '--logFile':
          logFile = value();
        case '--logVerbosity':
          verbosity = LogVerbosity.parse(value());
        case '--logToConsole':
          logToConsole = true;
        case '--suppressDiagnosticCodes':
          suppress = {
            for (final c in value().split(','))
              if (c.trim().isNotEmpty) c.trim(),
          };
        case '--diagnosticsDelay':
          final raw = value();
          final ms = int.tryParse(raw);
          if (ms == null || ms < 0) throw FormatException('Invalid --diagnosticsDelay "$raw".');
          delay = Duration(milliseconds: ms);
        case '--includeCompletionsWithSnippetText':
          snippets = true;
        case '--noSnippetCompletions':
          snippets = false;
        case '--useServerSideFileWatcher':
          serverWatcher = true;
        case '--useClientSideFileWatcher':
          serverWatcher = false;
        case '--dartSdk':
          dartSdk = value();
        case '--stdio':
          break;
        case '--clientProcessId':
          // Sent by some clients; the server exits when stdin closes, which
          // covers the client process dying.
          if (inlineValue == null && i + 1 < args.length && !args[i + 1].startsWith('-')) i++;
        default:
          warnings.add('Ignoring unknown option "${args[i]}".');
      }
    }
    return LanguageServerOptions(
      help: help,
      logFile: logFile,
      logVerbosity: verbosity ?? (logFile != null ? LogVerbosity.normal : LogVerbosity.off),
      logToConsole: logToConsole,
      suppressDiagnosticCodes: suppress,
      diagnosticsDelay: delay,
      snippetCompletions: snippets,
      useServerSideFileWatcher: serverWatcher,
      dartSdk: dartSdk,
      warnings: warnings,
    );
  }

  /// A copy with values from LSP `initializationOptions` applied, for clients
  /// that configure servers there rather than on the command line.
  LanguageServerOptions withInitializationOptions(Object? init) {
    if (init is! Map<String, Object?>) return this;
    final codes = init['suppressDiagnosticCodes'];
    final delay = init['diagnosticsDelay'];
    final snippets = init['snippetCompletions'];
    final sdk = init['dartSdk'];
    return LanguageServerOptions(
      help: help,
      logFile: logFile,
      logVerbosity: logVerbosity,
      logToConsole: logToConsole,
      suppressDiagnosticCodes: codes is List<Object?>
          ? {...suppressDiagnosticCodes, for (final c in codes) '$c'}
          : codes is String
              ? {
                  ...suppressDiagnosticCodes,
                  for (final c in codes.split(','))
                    if (c.trim().isNotEmpty) c.trim(),
                }
              : suppressDiagnosticCodes,
      diagnosticsDelay: delay is int && delay >= 0 ? Duration(milliseconds: delay) : diagnosticsDelay,
      snippetCompletions: snippets is bool ? snippets : snippetCompletions,
      useServerSideFileWatcher: useServerSideFileWatcher,
      dartSdk: sdk is String && sdk.isNotEmpty ? sdk : dartSdk,
      warnings: warnings,
    );
  }
}
