// Consistency checks between the VS Code extension (editors/vscode) and the
// server: grammar contributions, generated grammars, command and request
// names, and the command-line flags the client passes.
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/language_server/handlers/completion.dart' show applyCompletionEditsCommand;
import 'package:ngx_next/src/language_server/handlers/template_info.dart';
import 'package:ngx_next/src/language_server/options.dart';
import 'package:test/test.dart';

import '../../editors/vscode/tool/dart_grammars.dart' show dartGrammars, grammarJson;

/// `dart test` runs from the package root.
final extensionDir = Directory('editors/vscode').absolute.path;

Map<String, Object?> readJson(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

String readText(String relative) => File('$extensionDir/$relative').readAsStringSync();

/// Scopes provided by VS Code's built-in grammars and the Dart extension.
const hostScopes = {'source.dart', 'text.html.derivative', 'text.html.basic', 'source.css', 'source.css.scss', 'source.js'};

/// Unresolved includes inherited from Angular's grammars (TextMate ignores
/// them): expression.json refers to `#decorator` and
/// `#support-function-call-identifiers` rules it does not define.
const upstreamUnresolved = {'expression.ngx#decorator', 'expression.ngx#support-function-call-identifiers'};

/// Every `include` value in [node].
Iterable<String> includes(Object? node) sync* {
  if (node is Map) {
    final include = node['include'];
    if (include is String) yield include;
    for (final value in node.values) {
      yield* includes(value);
    }
  } else if (node is List) {
    for (final value in node) {
      yield* includes(value);
    }
  }
}

/// Every `match`/`begin`/`end`/`while` regex in [node].
Iterable<String> regexes(Object? node) sync* {
  if (node is Map) {
    for (final key in const ['match', 'begin', 'end', 'while']) {
      final value = node[key];
      if (value is String) yield value;
    }
    for (final value in node.values) {
      yield* regexes(value);
    }
  } else if (node is List) {
    for (final value in node) {
      yield* regexes(value);
    }
  }
}

void main() {
  final manifest = readJson('$extensionDir/package.json');
  final contributes = manifest['contributes']! as Map<String, Object?>;
  final grammars = (contributes['grammars']! as List).cast<Map<String, Object?>>();
  final contributedScopes = {for (final g in grammars) g['scopeName']! as String};

  group('grammar contributions', () {
    for (final contribution in grammars) {
      final scopeName = contribution['scopeName']! as String;
      test(scopeName, () {
        final file = File('$extensionDir/${contribution['path']}');
        expect(file.existsSync(), isTrue, reason: '${file.path} is missing');
        final grammar = readJson(file.path);
        expect(grammar['scopeName'], scopeName);
        // ngx scopes are renamed so they coexist with Angular's extension.
        expect(scopeName, endsWith('.ngx'));
        final repository = (grammar['repository'] as Map<String, Object?>?) ?? const {};
        for (final include in includes(grammar)) {
          if (include == r'$self' || include == r'$base') continue;
          if (include.startsWith('#')) {
            if (upstreamUnresolved.contains('$scopeName$include')) continue;
            expect(repository, contains(include.substring(1)), reason: '$scopeName: unresolved $include');
            continue;
          }
          final scope = include.split('#').first;
          expect(contributedScopes.union(hostScopes), contains(scope), reason: '$scopeName: unknown scope $include');
          expect(scope, isNot(endsWith('.ng')), reason: '$scopeName: Angular scope name $include not renamed');
        }
        for (final target in (contribution['injectTo'] as List?) ?? const []) {
          expect(hostScopes.union(contributedScopes), contains(target));
        }
      });
    }

    test('the generated Dart grammars are contributed', () {
      for (final file in dartGrammars.keys) {
        expect(grammars.map((g) => g['path']), contains('./syntaxes/$file'));
      }
    });

    test('the language configuration of the tag comment language exists', () {
      for (final language in (contributes['languages']! as List).cast<Map<String, Object?>>()) {
        expect(File('$extensionDir/${language['configuration']}').existsSync(), isTrue);
      }
    });
  });

  group('generated Dart grammars', () {
    for (final entry in dartGrammars.entries) {
      test('${entry.key} is up to date (dart run editors/vscode/tool/dart_grammars.dart)', () {
        expect(readText('syntaxes/${entry.key}'), grammarJson(entry.value));
      });

      test('${entry.key} regexes compile', () {
        for (final source in regexes(entry.value)) {
          expect(() => RegExp(source), returnsNormally, reason: source);
        }
      });
    }

    RegExp rule(String file, String name, [String key = 'begin']) {
      final repository = dartGrammars[file]!['repository']! as Map<String, Object?>;
      final node = repository[name]! as Map<String, Object?>;
      return RegExp(node[key]! as String);
    }

    test('annotation and named arguments', () {
      final annotation = rule('inline-template.json', 'ngAnnotation');
      expect(annotation.hasMatch('@Component('), isTrue);
      expect(annotation.hasMatch('@Directive ('), isTrue);
      expect(annotation.hasMatch('@Injectable('), isFalse);
      final template = rule('inline-template.json', 'inlineTemplate');
      expect(template.firstMatch('template: ')?[1], 'template');
      expect(template.hasMatch("templateUrl: 'a.html'"), isFalse);
      final styles = rule('inline-styles.json', 'inlineStyles');
      expect(styles.hasMatch("styleUrls: ['a.css']"), isFalse);
    });

    test('Dart string delimiters, longest quote first', () {
      final string = rule('inline-template.json', 'ngTemplate');
      expect(string.matchAsPrefix("'''<p>")?[1], "'''");
      expect(string.matchAsPrefix('"""<p>')?[1], '"""');
      expect(string.matchAsPrefix("'<p>")?[1], "'");
      final raw = rule('inline-template.json', 'ngTemplateRaw');
      expect(raw.firstMatch("r'''<p>")?[2], "'''");
      expect(raw.hasMatch("bar'<p>"), isFalse);
    });

    test('escapes and interpolation', () {
      final repository = dartGrammars['dart-string.json']!['repository']! as Map<String, Object?>;
      final escape = RegExp((repository['escape']! as Map<String, Object?>)['match']! as String);
      for (final e in [r'\$', r'\n', r'\x41', r'\u0041', r'\u{1F600}', r"\'"]) {
        expect(escape.matchAsPrefix(e)?[0], e);
      }
      final interpolation = ((repository['interpolation']! as Map<String, Object?>)['patterns']! as List)
          .cast<Map<String, Object?>>();
      expect(RegExp(interpolation[0]['begin']! as String).matchAsPrefix(r'${a}')?[0], r'${');
      expect(RegExp(interpolation[1]['match']! as String).matchAsPrefix(r'$name.x')?[2], 'name');
    });

    test('host bindings', () {
      final dynamicBinding = rule('host-object-literal.json', 'ngHostBindingDynamic');
      expect(dynamicBinding.firstMatch("  '(click)': 'onClick()'")?[3], '(click)');
      expect(dynamicBinding.firstMatch('"[class.active]": "isActive"')?[3], '[class.active]');
      expect(dynamicBinding.hasMatch("'role': 'button'"), isFalse);
      final staticBinding = rule('host-object-literal.json', 'ngHostBindingStatic');
      expect(staticBinding.firstMatch("'role': 'button'")?[3], 'role');
      final host = rule('host-object-literal.json', 'hostObjectLiteral');
      expect(host.hasMatch('host: const <String, String>{'), isTrue);
      expect(host.hasMatch('host: {'), isTrue);
    });
  });

  group('client and server agree on', () {
    final commands = {
      for (final c in (contributes['commands']! as List).cast<Map<String, Object?>>()) c['command']! as String,
    };
    final protocol = readText('src/protocol.ts');

    test('commands', () {
      expect(commands, containsAll([goToComponentCommand, applyCompletionEditsCommand]));
      expect(protocol, contains("'$goToComponentCommand'"));
      expect(protocol, contains("'$applyCompletionEditsCommand'"));
      final sources = [for (final f in ['commands.ts', 'extension.ts', 'client.ts']) readText('src/$f')].join();
      for (final command in commands) {
        expect(sources.contains("'$command'") || protocol.contains("'$command'"), isTrue,
            reason: '$command is contributed but not registered');
      }
    });

    test('custom requests and notifications', () {
      for (final method in [
        NgxRequests.getComponentsWithTemplateFile,
        NgxRequests.getTemplateLocationForComponent,
        NgxRequests.isInNgxProject,
        NgxNotifications.projectLoadingStart,
        NgxNotifications.projectLoadingFinish,
      ]) {
        expect(protocol, contains("'$method'"));
      }
    });

    test('command-line flags', () {
      final client = readText('src/client.ts') + readText('src/server_launcher.ts');
      final used = RegExp(r"'(--[A-Za-z]+)'").allMatches(client).map((m) => m[1]!).toSet();
      // The values the client passes with each flag (vscode-languageclient
      // adds --stdio and --clientProcessId for the stdio transport).
      final args = [
        '--logFile', '/tmp/ngx.log', //
        '--logVerbosity', 'verbose',
        '--suppressDiagnosticCodes', 'NG8103,NG8107',
        '--diagnosticsDelay', '300',
        '--noSnippetCompletions',
        '--useServerSideFileWatcher',
        '--dartSdk', '/sdk',
        '--stdio',
        '--clientProcessId=1234',
      ];
      expect(args, containsAll(used), reason: 'update this test for the new client flags');
      final options = LanguageServerOptions.parse(args);
      expect(options.warnings, isEmpty);
      expect(options.logFile, '/tmp/ngx.log');
      expect(options.logVerbosity, LogVerbosity.verbose);
      expect(options.suppressDiagnosticCodes, containsAll(['NG8103', 'NG8107']));
      expect(options.diagnosticsDelay, const Duration(milliseconds: 300));
      expect(options.snippetCompletions, isFalse);
      expect(options.useServerSideFileWatcher, isTrue);
      expect(options.dartSdk, '/sdk');
    });

    test('settings read by the client are contributed', () {
      final configuration = (contributes['configuration']! as List)
          .cast<Map<String, Object?>>()
          .expand((section) => (section['properties']! as Map<String, Object?>).keys)
          .toSet();
      final used = RegExp(r"'(ngx\.[A-Za-z.]+)'")
          .allMatches(readText('src/client.ts') + readText('src/config_change.ts') + readText('src/server_launcher.ts'))
          .map((m) => m[1]!)
          .where((key) => !commands.contains(key));
      for (final key in used) {
        // config_change.ts checks sections (`ngx.server`), the rest full keys.
        expect(configuration.any((setting) => setting == key || setting.startsWith('$key.')), isTrue,
            reason: '$key is not a contributed setting or section');
      }
    });
  });
}
