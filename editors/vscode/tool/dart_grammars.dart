// Source of the Dart-specific TextMate grammars in syntaxes/ (the
// counterpart of Angular's syntaxes/src/*.ts, adapted from TypeScript
// decorators/template literals to Dart annotations/strings).
//
//   dart run editors/vscode/tool/dart_grammars.dart
//
// regenerates inline-template.json, inline-styles.json,
// host-object-literal.json and dart-string.json. test/language_server/
// vscode_extension_test.dart fails when the JSON files are out of date.
//
// Differences from Angular:
// * TypeScript grammars scope decorators as `meta.decorator.ts`; the Dart
//   grammar has no such scope, so inline-template.ngx matches the
//   `@Component(...)`/`@Directive(...)` argument list itself and names it
//   `meta.annotation.ngx.dart`, which the styles and host grammars inject into.
// * Template, style and host binding values are Dart strings: '...', "...",
//   '''...''', """...""", their raw r-prefixed forms, and adjacent literals.
//   Non-raw string content is tagged `meta.embedded.ngx.dart-string`, where
//   dart-string.ngx highlights escapes (`\$event`, `\n`) and interpolation
//   (`$name`, `${expr}`) at any depth (also inside HTML attribute values).
import 'dart:convert';
import 'dart:io';

/// Quote alternatives, longest first.
const _quote = '(' "'''" '|' '"""' '|' "'" '|' '"' ')';

/// Token scope of the content of non-raw Dart strings.
const dartStringContent = 'meta.embedded.ngx.dart-string';

const _quoteBegin = 'string.quoted.dart punctuation.definition.string.begin.dart';
const _quoteEnd = 'string.quoted.dart punctuation.definition.string.end.dart';
const _rawPrefix = 'string.quoted.dart storage.type.string.raw.dart';
const _argumentName = 'variable.parameter.named-argument.dart';
const _colon = 'punctuation.separator.key-value.dart';

Map<String, Object?> _include(String ref) => {'include': ref};

/// A Dart string literal whose content is highlighted with [contentScope]
/// and [patterns]; [raw] selects the r-prefixed form (no escapes).
Map<String, Object?> _string(String contentScope, List<Map<String, Object?>> patterns, {required bool raw}) => raw
    ? {
        'begin': '(?<![\\w\$])(r)$_quote',
        'beginCaptures': {
          '1': {'name': _rawPrefix},
          '2': {'name': _quoteBegin},
        },
        'end': r'\2',
        'endCaptures': {
          '0': {'name': _quoteEnd},
        },
        'contentName': contentScope,
        'patterns': patterns,
      }
    : {
        'begin': _quote,
        'beginCaptures': {
          '1': {'name': _quoteBegin},
        },
        'end': r'\1',
        'endCaptures': {
          '0': {'name': _quoteEnd},
        },
        'contentName': '$contentScope $dartStringContent',
        'patterns': [_include('dart-string.ngx'), ...patterns],
      };

/// `name:` named argument of the annotation, up to the next argument.
Map<String, Object?> _namedArgument(String name, List<Map<String, Object?>> patterns) => {
      'begin': '($name)\\s*(:)',
      'beginCaptures': {
        '1': {'name': _argumentName},
        '2': {'name': _colon},
      },
      'end': r'(?=,|\))',
      'patterns': patterns,
    };

/// Balanced parentheses inside an argument value.
Map<String, Object?> _parens(List<Map<String, Object?>> patterns) => {
      'begin': r'\(',
      'beginCaptures': {
        '0': {'name': 'meta.brace.round.dart'},
      },
      'end': r'\)',
      'endCaptures': {
        '0': {'name': 'meta.brace.round.dart'},
      },
      'patterns': patterns,
    };

final inlineTemplate = <String, Object?>{
  'scopeName': 'inline-template.ngx',
  'injectionSelector': 'L:source.dart -comment -string -text.html',
  'patterns': [_include('#ngAnnotation')],
  'repository': {
    'ngAnnotation': {
      'begin': r'(@)(Component|Directive)\s*(\()',
      'beginCaptures': {
        '1': {'name': 'storage.type.annotation.dart'},
        '2': {'name': 'storage.type.annotation.dart'},
        '3': {'name': 'meta.brace.round.dart'},
      },
      'end': r'\)',
      'endCaptures': {
        '0': {'name': 'meta.brace.round.dart'},
      },
      'name': 'meta.annotation.ngx.dart',
      'patterns': [_include('#inlineTemplate'), _include('#dartParens'), _include('source.dart')],
    },
    'dartParens': _parens([_include('#dartParens'), _include('source.dart')]),
    'inlineTemplate': _namedArgument('template', [
      _include('#templateParens'),
      _include('#ngTemplateRaw'),
      _include('#ngTemplate'),
      _include('source.dart'),
    ]),
    'templateParens': _parens([
      _include('#templateParens'),
      _include('#ngTemplateRaw'),
      _include('#ngTemplate'),
      _include('source.dart'),
    ]),
    'ngTemplate': _string('text.html.derivative', [_include('text.html.derivative'), _include('template.ngx')],
        raw: false),
    'ngTemplateRaw': _string('text.html.derivative', [_include('text.html.derivative'), _include('template.ngx')],
        raw: true),
  },
};

final inlineStyles = <String, Object?>{
  'scopeName': 'inline-styles.ngx',
  'injectionSelector': 'L:meta.annotation.ngx.dart -comment -string -text.html -source.css',
  'patterns': [_include('#inlineStyles')],
  'repository': {
    'inlineStyles': _namedArgument('styles', [
      _include('#styleParens'),
      _include('#dartListLiteral'),
      _include('#styleRaw'),
      _include('#style'),
      _include('source.dart'),
    ]),
    'styleParens': _parens([
      _include('#styleParens'),
      _include('#dartListLiteral'),
      _include('#styleRaw'),
      _include('#style'),
      _include('source.dart'),
    ]),
    'dartListLiteral': {
      'begin': r'(?:\b(const)\s+)?(?:(<)\s*(String)\s*(>)\s*)?(\[)',
      'beginCaptures': {
        '1': {'name': 'storage.modifier.dart'},
        '2': {'name': 'punctuation.definition.typeparameters.begin.dart'},
        '3': {'name': 'support.class.dart'},
        '4': {'name': 'punctuation.definition.typeparameters.end.dart'},
        '5': {'name': 'meta.brace.square.dart'},
      },
      'end': r'\]',
      'endCaptures': {
        '0': {'name': 'meta.brace.square.dart'},
      },
      'patterns': [_include('#styleRaw'), _include('#style'), _include('source.dart')],
    },
    'style': _string('source.css.scss', [_include('source.css.scss')], raw: false),
    'styleRaw': _string('source.css.scss', [_include('source.css.scss')], raw: true),
  },
};

final hostObjectLiteral = <String, Object?>{
  'scopeName': 'host-object-literal.ngx',
  'injectionSelector': 'L:meta.annotation.ngx.dart -comment -string -text.html -expression.ng',
  'patterns': [_include('#hostObjectLiteral')],
  'repository': {
    // `host: {...}`, optionally `const` and/or `<String, String>`.
    'hostObjectLiteral': {
      'begin': r'(host)\s*(:)\s*(?:(const)\s+)?(<[^>]*>)?\s*(\{)',
      'beginCaptures': {
        '1': {'name': _argumentName},
        '2': {'name': _colon},
        '3': {'name': 'storage.modifier.dart'},
        '4': {
          'patterns': [_include('source.dart')],
        },
        '5': {'name': 'punctuation.section.block.begin.dart'},
      },
      'end': r'\}',
      'endCaptures': {
        '0': {'name': 'punctuation.section.block.end.dart'},
      },
      'contentName': 'hostbindings.ng',
      'patterns': [
        // `'(event)': '...'`, `'[prop]': '...'`.
        _include('#ngHostBindingDynamic'),
        // `'attr': 'value'`.
        _include('#ngHostBindingStatic'),
        _include('source.dart'),
      ],
    },
    'ngHostBindingDynamic': {
      'begin': r'''\s*(r?)('|")([\[(].*?[\])])(\2)\s*(:)''',
      'beginCaptures': {
        '1': {'name': _rawPrefix},
        '2': {'name': 'string'},
        '3': {'name': 'entity.other.attribute-name.html'},
        '4': {'name': 'string'},
        '5': {'name': _colon},
      },
      'contentName': 'hostbinding.dynamic.ng',
      'patterns': [_include('#ngHostBindingDynamicValueRaw'), _include('#ngHostBindingDynamicValue')],
      'end': r'(?=,|\})',
    },
    'ngHostBindingDynamicValue': _string('expression.ng', [_include('expression.ngx')], raw: false),
    'ngHostBindingDynamicValueRaw': _string('expression.ng', [_include('expression.ngx')], raw: true),
    'ngHostBindingStatic': {
      'begin': r'''\s*(r?)('|")?([^'"]*?)(\2)?\s*(:)''',
      'beginCaptures': {
        '1': {'name': _rawPrefix},
        '2': {'name': 'string'},
        '3': {'name': 'entity.other.attribute-name.html'},
        '4': {'name': 'string'},
        '5': {'name': _colon},
      },
      'end': r'(?=,|\})',
      'contentName': 'hostbinding.static.ng',
      // Plain Dart for the value: strings, escapes and constants.
      'patterns': [_include('source.dart')],
    },
  },
};

final dartString = <String, Object?>{
  'scopeName': 'dart-string.ngx',
  'injectionSelector': 'L:$dartStringContent -meta.embedded.expression.dart',
  'patterns': [_include('#escape'), _include('#interpolation')],
  'repository': {
    'escape': {
      'match': r'\\(?:x[0-9A-Fa-f]{2}|u[0-9A-Fa-f]{4}|u\{[0-9A-Fa-f]{1,6}\}|[\s\S])',
      'name': 'constant.character.escape.dart',
    },
    'interpolation': {
      'patterns': [
        {
          'begin': r'\$\{',
          'beginCaptures': {
            '0': {'name': 'punctuation.definition.template-expression.begin.dart'},
          },
          'end': r'\}',
          'endCaptures': {
            '0': {'name': 'punctuation.definition.template-expression.end.dart'},
          },
          'name': 'meta.embedded.expression.dart',
          'contentName': 'source.dart',
          'patterns': [_include('source.dart')],
        },
        {
          'match': r'(\$)([A-Za-z_][A-Za-z0-9_]*)',
          'name': 'meta.embedded.expression.dart',
          'captures': {
            '1': {'name': 'punctuation.definition.template-expression.begin.dart'},
            '2': {'name': 'variable.other.dart'},
          },
        },
      ],
    },
  },
};

/// File name -> grammar.
final dartGrammars = <String, Map<String, Object?>>{
  'inline-template.json': inlineTemplate,
  'inline-styles.json': inlineStyles,
  'host-object-literal.json': hostObjectLiteral,
  'dart-string.json': dartString,
};

/// The JSON text written for [grammar].
String grammarJson(Map<String, Object?> grammar) => '${const JsonEncoder.withIndent('  ').convert({
      'information_for_contributors': [
        'Generated by editors/vscode/tool/dart_grammars.dart. Do not edit by hand.',
      ],
      ...grammar,
    })}\n';

void main() {
  final target = Directory.fromUri(Platform.script.resolve('../syntaxes/'))..createSync(recursive: true);
  for (final entry in dartGrammars.entries) {
    File('${target.path}${entry.key}').writeAsStringSync(grammarJson(entry.value));
    stdout.writeln('wrote syntaxes/${entry.key}');
  }
}
