/**
 * Grammar cases: a Dart source and the scopes expected (or not expected) at
 * the first character of given substrings. Template, style and host grammars
 * must only apply inside `@Component(...)`/`@Directive(...)` arguments.
 */

export interface Expectation {
  /** The substring whose first character is checked. */
  text: string;
  /** Which match of [text] (0-based, counted over the whole source). */
  occurrence?: number;
  /** Scopes that must be on the token. */
  has?: string[];
  /** Scopes (or scope prefixes) that must not be on the token. */
  lacks?: string[];
}

export interface GrammarCase {
  name: string;
  source: string;
  expect: Expectation[];
}

const html = 'text.html.derivative';
const annotation = 'meta.annotation.ngx.dart';
const escape = 'constant.character.escape.dart';
const dartExpression = 'meta.embedded.expression.dart';

export const cases: GrammarCase[] = [
  {
    name: 'triple-quoted inline template with interpolation, blocks and escapes',
    source: [
      '@Component(',
      "  selector: 'my-app',",
      "  template: '''",
      '    <h1>{{ title }}</h1>',
      '    @if (show) {',
      '      <p>{{ count }}</p>',
      '    }',
      '    @for (item of items; track item.id) {',
      '      <li>\\$index</li>',
      '    }',
      "  ''',",
      ')',
      'class App {}',
    ].join('\n'),
    expect: [
      {text: '@Component', has: [annotation, 'storage.type.annotation.dart']},
      {text: 'template', has: ['variable.parameter.named-argument.dart']},
      {text: 'my-app', has: ['string.interpolated.single.dart'], lacks: [html]},
      {text: '<h1', has: [html, 'meta.tag.html', annotation]},
      {text: '{{', has: ['punctuation.definition.block.ts']},
      {text: 'title', has: ['expression.ng']},
      {text: 'if', has: ['keyword.control.block.kind.ng', 'control.block.ng']},
      {text: 'show', has: ['control.block.expression.ng']},
      {text: 'count', has: ['expression.ng']},
      {text: 'for', has: ['keyword.control.block.kind.ng']},
      {text: '\\$index', has: [escape, html]},
      {text: 'class App', lacks: [annotation, html]},
    ],
  },
  {
    name: 'templateUrl is not a template',
    source: "@Component(selector: 'a', templateUrl: 'app.html')\nclass A {}",
    expect: [{text: 'app.html', lacks: [html]}],
  },
  {
    name: 'raw template: no Dart escapes or interpolation',
    source: "@Component(selector: 'a', template: r'<p>$x \\n {{ y }}</p>')\nclass A {}",
    expect: [
      {text: "r'", has: ['storage.type.string.raw.dart']},
      {text: '<p>', has: [html]},
      {text: '$x', has: [html], lacks: [dartExpression, escape]},
      {text: '\\n', lacks: [escape]},
      {text: 'y }}', has: ['expression.ng']},
    ],
  },
  {
    name: 'Dart interpolation in a non-raw template, also inside attribute values',
    source: [
      '@Component(',
      "  selector: 'a',",
      "  template: '<p title=\"$who\">$name ${a + b}</p>',",
      ')',
      'class A {}',
    ].join('\n'),
    expect: [
      {text: '$name', has: [dartExpression, 'punctuation.definition.template-expression.begin.dart', html]},
      {text: 'name ', has: ['variable.other.dart']},
      {text: '${', has: ['punctuation.definition.template-expression.begin.dart']},
      {text: 'a + b', has: [dartExpression, 'source.dart']},
      {text: '$who', has: [dartExpression, 'meta.attribute.html']},
    ],
  },
  {
    name: 'escaped quote does not end the template',
    source: "@Component(selector: 'a', template: '<p>it\\'s {{ v }}</p>')\nclass A {}",
    expect: [
      {text: "\\'", has: [escape, html]},
      {text: 'v }}', has: ['expression.ng']},
      {text: '</p>', has: [html, 'meta.tag.html']},
    ],
  },
  {
    name: 'parenthesized and adjacent template strings',
    source: [
      '@Component(',
      "  selector: 'a',",
      "  template: ('<p>{{ first }}</p>'",
      "      '<b>{{ second }}</b>'),",
      ')',
      'class A {}',
      '@Component(',
      "  selector: 'b',",
      "  template: '<i>{{ third }}</i>' r'<u>{{ fourth }}</u>',",
      ')',
      'class B {}',
    ].join('\n'),
    expect: [
      {text: 'first', has: ['expression.ng', html]},
      {text: 'second', has: ['expression.ng', html]},
      {text: 'third', has: ['expression.ng', html]},
      {text: 'fourth', has: ['expression.ng', html]},
      {text: 'class B', lacks: [annotation]},
    ],
  },
  {
    name: 'styles: string and list literals are SCSS',
    source: [
      '@Component(',
      "  selector: 'a',",
      "  styles: const <String>['h1 { color: red; }', r'''p { margin: 0; }'''],",
      "  template: '<h1>x</h1>',",
      ')',
      'class A {}',
      "@Component(selector: 'b', styles: ['.x { }'], template: '')",
      'class B {}',
    ].join('\n'),
    expect: [
      {text: 'h1 {', has: ['source.css.scss'], lacks: [html]},
      {text: 'p {', has: ['source.css.scss']},
      {text: 'const', has: ['storage.modifier.dart']},
      {text: '<h1>', has: [html], lacks: ['source.css.scss']},
      {text: '.x', has: ['source.css.scss']},
    ],
  },
  {
    name: 'host bindings',
    source: [
      '@Directive(',
      "  selector: '[tooltip]',",
      '  host: {',
      "    '(click)': 'onClick(\\$event)',",
      "    '[class.active]': 'isActive',",
      "    'role': 'button',",
      '  },',
      ')',
      'class Tooltip {}',
    ].join('\n'),
    expect: [
      {text: 'host', has: ['variable.parameter.named-argument.dart', annotation]},
      {text: '(click)', has: ['entity.other.attribute-name.html']},
      {text: 'onClick', has: ['expression.ng', 'hostbinding.dynamic.ng']},
      {text: '\\$event', has: [escape]},
      {text: '[class.active]', has: ['entity.other.attribute-name.html']},
      {text: 'isActive', has: ['expression.ng']},
      {text: 'role', has: ['entity.other.attribute-name.html']},
      {text: 'button', has: ['hostbinding.static.ng'], lacks: ['expression.ng']},
      {text: 'tooltip', lacks: ['entity.other.attribute-name.html', 'expression.ng']},
    ],
  },
  {
    name: 'commented-out annotations are not highlighted',
    source: [
      "// @Component(selector: 'a', template: '<p>{{ x }}</p>')",
      "/* @Component(selector: 'b', template: '<p>{{ y }}</p>') */",
      'class A {}',
    ].join('\n'),
    expect: [
      {text: '<p>', occurrence: 0, has: ['comment.line.double-slash.dart'], lacks: [html, annotation]},
      {text: '<p>', occurrence: 1, has: ['comment.block.dart'], lacks: [html, annotation]},
    ],
  },
  {
    name: 'template arguments outside ngx annotations are plain Dart strings',
    source: [
      "final t = foo(template: '<div>{{ x }}</div>');",
      "@Injectable(template: '<div>{{ y }}</div>')",
      'class A {}',
    ].join('\n'),
    expect: [
      {text: '<div>', occurrence: 0, has: ['string.interpolated.single.dart'], lacks: [html]},
      {text: '<div>', occurrence: 1, lacks: [html, annotation]},
    ],
  },
];
