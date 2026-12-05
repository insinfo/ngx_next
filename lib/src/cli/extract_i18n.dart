// `ngx extract-i18n`: extracts the i18n messages of every component template of a package into a
// translation source file, like `ng extract-i18n`.
//
// Pipeline (see lib/src/compiler/i18n/template_extraction.dart for the details):
//   components (Program + MetadataExtractor)
//     -> template (inline `template:` or `templateUrl:`)
//     -> HtmlParser + i18n meta passes (exactly like Angular's `parseTemplate()`)
//     -> the `$localize` messages the template pipeline would emit, as `ParsedMessage`s
//     -> duplicate check + `@angular/localize/tools` serializer (xlf, xlf2, xmb, json, arb,
//        legacy-migrate)
// No build_runner, no package:analyzer.

import 'dart:io';

import '../compiler/dart_scanner/dart_scanner.dart' show mightContainAngularAnnotations;
import '../compiler/i18n/template_extraction.dart';
import '../compiler/ml_parser/lexer.dart' show LexerRange;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/parse_util.dart';
import '../localize/messages.dart';
import '../localize/tools/diagnostics.dart';
import '../localize/tools/extract/duplicates.dart';
import '../localize/tools/extract/translation_files/arb_translation_serializer.dart';
import '../localize/tools/extract/translation_files/format_options.dart';
import '../localize/tools/extract/translation_files/json_translation_serializer.dart';
import '../localize/tools/extract/translation_files/legacy_message_id_migration_serializer.dart';
import '../localize/tools/extract/translation_files/translation_serializer.dart';
import '../localize/tools/extract/translation_files/xliff1_translation_serializer.dart';
import '../localize/tools/extract/translation_files/xliff2_translation_serializer.dart';
import '../localize/tools/extract/translation_files/xmb_translation_serializer.dart';

/// The translation file formats accepted by `--format` (same names as `ng extract-i18n`).
const List<String> extractI18nFormats = <String>[
  'xlf', 'xlif', 'xliff', 'xlf2', 'xlif2', 'xliff2', 'xmb', 'json', 'arb', 'legacy-migrate', //
];

/// Thrown when extraction fails (template errors, error-level duplicate messages, bad options).
class ExtractI18nException implements Exception {
  ExtractI18nException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The result of [runExtractI18n].
class ExtractI18nResult {
  ExtractI18nResult({
    required this.outputPath,
    required this.content,
    required this.messages,
    required this.diagnostics,
    required this.templateCount,
  });

  /// Absolute path of the written (or, with `write: false`, would-be) translation file.
  final String outputPath;

  /// The serialized translation file.
  final String content;

  /// The extracted messages (before de-duplication by the serializer).
  final List<ParsedMessage> messages;

  /// Warnings (e.g. duplicate messages with `warning` handling, legacy-migrate notes).
  final Diagnostics diagnostics;

  /// Number of component templates processed.
  final int templateCount;
}

/// Extracts the i18n messages of the package at [root].
///
/// * [format]: one of [extractI18nFormats] (`xlf` = XLIFF 1.2, `xlf2` = XLIFF 2.0, `xmb`, `json`,
///   `arb`, `legacy-migrate`).
/// * [outFile]: output file, relative to [root] unless absolute (default `messages.<ext>` in
///   [root]).
/// * [locale]: the source locale written in the file (default `en-US`, like the Angular CLI).
/// * [useLegacyIds]: whether the XLIFF/XMB serializers use the legacy (sha1/decimal) ids of
///   template messages (Angular's `enableI18nLegacyMessageIdFormat` default: `true`).
/// * [enableI18nLegacyMessageIdFormat]: whether legacy ids are computed at all.
/// * [duplicateMessageHandling]: how messages with the same id but different text are reported.
/// * [formatOptions]: serializer options (`xml:space` for XLIFF).
/// * [dirs]: the package directories scanned for components.
/// * [write]: write the file (default) or only return its content.
ExtractI18nResult runExtractI18n(
  String root, {
  String format = 'xlf',
  String? outFile,
  String locale = 'en-US',
  bool useLegacyIds = true,
  bool enableI18nLegacyMessageIdFormat = true,
  DiagnosticHandlingStrategy duplicateMessageHandling = DiagnosticHandlingStrategy.warning,
  FormatOptions formatOptions = const <String, String>{},
  List<String> dirs = const <String>['lib', 'web', 'bin', 'example'],
  bool write = true,
}) {
  if (!extractI18nFormats.contains(format)) {
    throw ExtractI18nException(
        'No translation serializer can handle the provided format: $format');
  }
  final rootDir = Directory(root).absolute;
  final basePath = _normalizeDir(rootDir.path);
  final program = Program(PackageResolver.load(rootDir));
  final extractor = MetadataExtractor(program);

  final messages = <ParsedMessage>[];
  final errors = <String>[];
  var templateCount = 0;

  for (final file in Program.discoverSources(rootDir, dirs: dirs)) {
    final lib = program.load(file.absolute.uri);
    if (lib == null || lib.isPart || !mightContainAngularAnnotations(lib.source)) continue;
    final meta = extractor.extract(lib);
    for (final d in meta.diagnostics) {
      if (d.isError) errors.add(d.toString());
    }
    for (final directive in meta.directives) {
      if (directive is! ComponentMeta) continue;
      final source = _templateSource(program, lib, directive, errors);
      if (source == null) continue;
      templateCount++;
      final result = extractTemplateMessages(
        source.template,
        source.path,
        filePath: source.path,
        options: TemplateExtractionOptions(
          preserveWhitespaces: directive.preserveWhitespaces,
          enableI18nLegacyMessageIdFormat: enableI18nLegacyMessageIdFormat,
          range: source.range,
        ),
      );
      for (final e in result.errors) {
        if (e.level == ParseErrorLevel.ERROR) errors.add(e.toString());
      }
      messages.addAll(result.messages);
    }
  }

  if (errors.isNotEmpty) {
    throw ExtractI18nException('Failed to extract messages\nERRORS:\n'
        '${errors.map((e) => ' - $e').join('\n')}');
  }

  final diagnostics = checkDuplicateMessages(messages, duplicateMessageHandling, basePath);
  if (diagnostics.hasErrors) {
    throw ExtractI18nException(diagnostics.formatDiagnostics('Failed to extract messages'));
  }

  final outputPath = _resolve(basePath, outFile ?? 'messages.${_defaultExtension(format)}');
  final serializer =
      _getSerializer(format, locale, basePath, useLegacyIds, formatOptions, diagnostics);
  final content = serializer.serialize(messages);
  if (write) {
    final out = File(outputPath);
    out.parent.createSync(recursive: true);
    out.writeAsStringSync(content);
  }
  return ExtractI18nResult(
    outputPath: outputPath,
    content: content,
    messages: messages,
    diagnostics: diagnostics,
    templateCount: templateCount,
  );
}

/// Command line entry point: `ngx extract-i18n [options] [root]`. Returns the exit code.
int extractI18nMain(List<String> args, {IOSink? out, IOSink? err}) {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  var format = 'xlf';
  String? outFile;
  String? outputPath;
  var locale = 'en-US';
  var useLegacyIds = true;
  var duplicates = DiagnosticHandlingStrategy.warning;
  final formatOptions = <String, String>{};
  String? root;

  String? valueOf(String arg, String name, Iterator<String> it) {
    if (arg == name) return it.moveNext() ? it.current : null;
    if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
    return null;
  }

  final it = args.iterator;
  while (it.moveNext()) {
    final arg = it.current;
    String? v;
    if (arg == '-h' || arg == '--help') {
      stdoutSink.writeln(_usage);
      return 0;
    } else if ((v = valueOf(arg, '--format', it)) != null) {
      format = v!;
    } else if ((v = valueOf(arg, '--out-file', it)) != null) {
      outFile = v;
    } else if ((v = valueOf(arg, '--output-path', it)) != null) {
      outputPath = v;
    } else if ((v = valueOf(arg, '--locale', it)) != null) {
      locale = v!;
    } else if ((v = valueOf(arg, '--duplicate-message-handling', it)) != null) {
      final strategy = _strategyFromName(v!);
      if (strategy == null) {
        stderrSink.writeln('Invalid --duplicate-message-handling: $v (error|warning|ignore)');
        return 64;
      }
      duplicates = strategy;
    } else if ((v = valueOf(arg, '--format-option', it)) != null) {
      final eq = v!.indexOf('=');
      if (eq <= 0) {
        stderrSink.writeln('Invalid --format-option: $v (expected name=value)');
        return 64;
      }
      formatOptions[v.substring(0, eq)] = v.substring(eq + 1);
    } else if (arg == '--legacy-ids') {
      useLegacyIds = true;
    } else if (arg == '--no-legacy-ids') {
      useLegacyIds = false;
    } else if (arg.startsWith('-')) {
      stderrSink.writeln('Unknown option: $arg\n$_usage');
      return 64;
    } else {
      root = arg;
    }
  }

  final rootPath = root ?? Directory.current.path;
  final file = outFile ?? 'messages.${_defaultExtension(format)}';
  final target = outputPath == null ? file : '$outputPath/$file';
  try {
    final sw = Stopwatch()..start();
    final result = runExtractI18n(
      rootPath,
      format: format,
      outFile: target,
      locale: locale,
      useLegacyIds: useLegacyIds,
      duplicateMessageHandling: duplicates,
      formatOptions: formatOptions,
    );
    if (result.diagnostics.messages.isNotEmpty) {
      stderrSink.writeln(result.diagnostics.formatDiagnostics('Messages extracted with warnings'));
    }
    stdoutSink.writeln('ngx: extracted ${result.messages.length} messages from '
        '${result.templateCount} templates to ${result.outputPath} '
        'in ${sw.elapsedMilliseconds} ms');
    return 0;
  } on ExtractI18nException catch (e) {
    stderrSink.writeln(e.message);
    return 1;
  } on ProgramError catch (e) {
    stderrSink.writeln(e.message);
    return 1;
  } on FormatOptionsError catch (e) {
    stderrSink.writeln(e);
    return 64;
  }
}

const String _usage = '''
Usage: ngx extract-i18n [options] [package-root]

Extracts the i18n messages of the component templates into a translation source file.

Options:
  --format <fmt>                       xlf (default), xlf2, xmb, json, arb, legacy-migrate
  --out-file <file>                    output file name (default messages.<ext>)
  --output-path <dir>                  output directory, relative to the package root
  --locale <locale>                    source locale (default en-US)
  --[no-]legacy-ids                    use legacy message ids in xlf/xlf2/xmb (default on)
  --duplicate-message-handling <how>   error | warning (default) | ignore
  --format-option <name=value>         serializer option (e.g. xml:space=preserve)''';

DiagnosticHandlingStrategy? _strategyFromName(String name) => switch (name) {
      'error' => DiagnosticHandlingStrategy.error,
      'warning' => DiagnosticHandlingStrategy.warning,
      'ignore' => DiagnosticHandlingStrategy.ignore,
      _ => null,
    };

String _defaultExtension(String format) => switch (format) {
      'xmb' => 'xmb',
      'json' || 'legacy-migrate' => 'json',
      'arb' => 'arb',
      _ => 'xlf',
    };

TranslationSerializer _getSerializer(
  String format,
  String sourceLocale,
  String basePath,
  bool useLegacyIds,
  FormatOptions formatOptions,
  Diagnostics diagnostics,
) {
  switch (format) {
    case 'xlf':
    case 'xlif':
    case 'xliff':
      return Xliff1TranslationSerializer(sourceLocale, basePath, useLegacyIds, formatOptions);
    case 'xlf2':
    case 'xlif2':
    case 'xliff2':
      return Xliff2TranslationSerializer(sourceLocale, basePath, useLegacyIds, formatOptions);
    case 'xmb':
      return XmbTranslationSerializer(basePath, useLegacyIds);
    case 'json':
      return SimpleJsonTranslationSerializer(sourceLocale);
    case 'arb':
      return ArbTranslationSerializer(sourceLocale, basePath);
    case 'legacy-migrate':
      return LegacyMessageIdMigrationSerializer(diagnostics);
  }
  throw ExtractI18nException('No translation serializer can handle the provided format: $format');
}

class _TemplateSource {
  _TemplateSource(this.template, this.path, this.range);

  final String template;
  final String path;
  final LexerRange? range;
}

_TemplateSource? _templateSource(
    Program program, LibraryNode lib, ComponentMeta component, List<String> errors) {
  final inline = component.template;
  if (inline != null) {
    final offset = component.templateOffset;
    return _TemplateSource(
      inline,
      lib.path,
      offset == null ? null : _inlineTemplateRange(lib.source, offset, inline.length),
    );
  }
  final url = component.templateUrl;
  if (url == null) return null;
  final parsed = Uri.parse(url);
  final Uri? fileUri = parsed.scheme == 'package'
      ? program.packages.resolve(parsed)
      : File(lib.path).absolute.uri.resolveUri(parsed);
  final path = fileUri?.toFilePath();
  if (path == null || !File(path).existsSync()) {
    errors.add('${lib.path}: could not find templateUrl "$url" of ${component.classInfo.name}');
    return null;
  }
  return _TemplateSource(File(path).readAsStringSync(), path, null);
}

/// The lexer range that makes the line/column numbers of an inline template refer to the Dart
/// file: [literalOffset] is the offset of the string literal (prefix and quotes included).
///
/// TODO(i18n): templates whose literal uses escape sequences (`\n`, `\$`, ...) or adjacent string
/// concatenation are parsed from their decoded value, so positions after the first escape /
/// segment drift from the Dart source. Exact mapping needs the scanner to expose the raw literal
/// segments (then parse with `escapedString`, like Angular does for TypeScript literals).
LexerRange _inlineTemplateRange(String source, int literalOffset, int length) {
  var i = literalOffset;
  if (i < source.length && (source[i] == 'r' || source[i] == 'R')) i++;
  if (source.startsWith("'''", i) || source.startsWith('"""', i)) {
    i += 3;
    // Dart drops the first line of a multi-line string when it only contains whitespace.
    var j = i;
    while (j < source.length && (source[j] == ' ' || source[j] == '\t')) {
      j++;
    }
    if (j < source.length && source[j] == '\n') {
      i = j + 1;
    } else if (j + 1 < source.length && source[j] == '\r' && source[j + 1] == '\n') {
      i = j + 2;
    }
  } else if (i < source.length && (source[i] == "'" || source[i] == '"')) {
    i++;
  }
  var line = 0;
  var lineStart = 0;
  for (var k = 0; k < i && k < source.length; k++) {
    if (source.codeUnitAt(k) == 0x0a) {
      line++;
      lineStart = k + 1;
    }
  }
  return LexerRange(startPos: 0, startLine: line, startCol: i - lineStart, endPos: length);
}

String _normalizeDir(String path) =>
    path.length > 1 && path.endsWith(Platform.pathSeparator)
        ? path.substring(0, path.length - 1)
        : path;

String _resolve(String base, String path) {
  if (File(path).isAbsolute) return path;
  return File('$base${Platform.pathSeparator}$path').absolute.path;
}
