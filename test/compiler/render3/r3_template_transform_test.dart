// Ported from angular/packages/compiler/test/render3/r3_template_transform_spec.ts
// (elements, bindings, templates, events, references, ng-content, errors, script/style, link,
// ngNonBindable). Control flow, @defer and @let live in r3_control_flow_test.dart.

import 'package:ngx_next/src/compiler/expression_parser/ast.dart'
    show BindingType, ParsedEventType;
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as t;
import 'package:test/test.dart';

import 'util.dart';

Matcher throwsMsg(Pattern pattern) =>
    throwsA(predicate((Object? e) => pattern.allMatches('$e').isNotEmpty,
        'error matching $pattern'));

void main() {
  group('R3 template transform', () {
    group('ParseSpan on nodes toString', () {
      test('should create valid text span on Element with adjacent start and end tags',
          () {
        expect(parseR3('<div></div>').nodes[0].sourceSpan.toString(),
            '<div></div>');
      });
    });

    group('Boundary blocks', () {
      test('should parse @boundary blocks with multiple @error blocks', () {
        expect(humanizeHtml('''
        @boundary {
          <div>Content</div>
        } @error (when err instanceof SpecificError) {
          <div>Specific Error</div>
        } @error (let err) {
          <div>General Error {{ err }}</div>
        }
      '''), [
          ['BoundaryBlock'],
          ['Element', 'div'],
          ['Text', 'Content'],
          ['BoundaryErrorBlock', 'err instanceof SpecificError'],
          ['Variable', r'$error', r'$error'],
          ['Variable', r'$reset', r'$reset'],
          ['Element', 'div'],
          ['Text', 'Specific Error'],
          ['BoundaryErrorBlock', null],
          ['Variable', r'$error', r'$error'],
          ['Variable', r'$reset', r'$reset'],
          ['Variable', 'err', r'$error'],
          ['Element', 'div'],
          ['BoundText', 'General Error {{ err }}'],
        ]);
      });
    });

    group('Nodes without binding', () {
      test('should parse incomplete tags terminated by EOF', () {
        expect(humanizeHtml('<a', ignoreError: true), [
          ['Element', 'a']
        ]);
      });

      test('should parse incomplete tags terminated by another tag', () {
        expect(humanizeHtml('<a <span></span>', ignoreError: true), [
          ['Element', 'a'],
          ['Element', 'span'],
        ]);
      });

      test('should parse text nodes', () {
        expect(humanizeHtml('a'), [
          ['Text', 'a']
        ]);
      });

      test('should parse elements with attributes', () {
        expect(humanizeHtml('<div a=b></div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'a', 'b'],
        ]);
      });

      test('should parse ngContent', () {
        expect(humanizeHtml('<ng-content select="a"></ng-content>'), [
          ['Content', 'a'],
          ['TextAttribute', 'select', 'a'],
        ]);
      });

      test('should parse ngContent when it contains WS only', () {
        expect(humanizeHtml('<ng-content select="a">    \n   </ng-content>'), [
          ['Content', 'a'],
          ['TextAttribute', 'select', 'a'],
        ]);
      });

      test('should parse ngContent regardless the namespace', () {
        expect(
            humanizeHtml('<svg><ng-content select="a"></ng-content></svg>'), [
          ['Element', ':svg:svg'],
          ['Content', 'a'],
          ['TextAttribute', 'select', 'a'],
        ]);
      });

      test('should indicate whether an element is void', () {
        final nodes = parseR3('<input><div></div>').nodes.cast<t.Element>();
        expect(nodes[0].name, 'input');
        expect(nodes[0].isVoid, isTrue);
        expect(nodes[1].name, 'div');
        expect(nodes[1].isVoid, isFalse);
      });

      test('should mark self-closing elements', () {
        expect(humanizeHtml('<my-cmp/>'), [
          ['Element', 'my-cmp', '#selfClosing']
        ]);
      });
    });

    group('Bound text nodes', () {
      test('should parse bound text nodes', () {
        expect(humanizeHtml('{{a}}'), [
          ['BoundText', '{{ a }}']
        ]);
      });

      test('should parse mixed text and interpolations', () {
        expect(humanizeHtml('Hello {{name}}!'), [
          ['BoundText', 'Hello {{ name }}!']
        ]);
      });
    });

    group('Bound attributes', () {
      test('should parse mixed case bound properties', () {
        expect(humanizeHtml('<div [someProp]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'someProp', 'v'],
        ]);
      });

      test('should parse bound properties via bind- ', () {
        expect(humanizeHtml('<div bind-prop="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'prop', 'v'],
        ]);
      });

      test('should report missing property names in bind- syntax', () {
        expect(() => parseR3('<div bind-></div>'),
            throwsMsg('Property name is missing in binding'));
      });

      test('should parse bound properties via {{...}}', () {
        expect(humanizeHtml('<div prop="{{v}}"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'prop', '{{ v }}'],
        ]);
      });

      test('should parse dash case bound properties', () {
        expect(humanizeHtml('<div [some-prop]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'some-prop', 'v'],
        ]);
      });

      test('should parse dotted name bound properties', () {
        expect(humanizeHtml('<div [d.ot]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'd.ot', 'v'],
        ]);
      });

      test('should not normalize property names via the element schema', () {
        expect(humanizeHtml('<div [mappedAttr]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Property, 'mappedAttr', 'v'],
        ]);
      });

      test('should parse mixed case bound attributes', () {
        expect(humanizeHtml('<div [attr.someAttr]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Attribute, 'someAttr', 'v'],
        ]);
      });

      test('should parse and dash case bound classes', () {
        expect(humanizeHtml('<div [class.some-class]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Class, 'some-class', 'v'],
        ]);
      });

      test('should parse mixed case bound classes', () {
        expect(humanizeHtml('<div [class.someClass]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Class, 'someClass', 'v'],
        ]);
      });

      test('should parse bound classes with dots in the name', () {
        expect(
            humanizeHtml('<div [class.px-3.5]="v" [class.a.b.c]="w"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Class, 'px-3.5', 'v'],
          ['BoundAttribute', BindingType.Class, 'a.b.c', 'w'],
        ]);
      });

      test('should parse mixed case bound styles', () {
        expect(humanizeHtml('<div [style.someStyle]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Style, 'someStyle', 'v'],
        ]);
      });

      test('should parse style bindings with units', () {
        final el = parseR3('<div [style.width.px]="w"></div>').nodes[0]
            as t.Element;
        expect(el.inputs.single.type, BindingType.Style);
        expect(el.inputs.single.name, 'width');
        expect(el.inputs.single.unit, 'px');
      });

      test('should parse class bindings with various characters', () {
        expect(
            humanizeHtml('<foo [class.text-primary/80]="expr" '
                '[class.data-active:text-green-300/80]="expr2" '
                "[class.data-[size='large']:p-8] = \"expr3\" some-attr/>"),
            [
              ['Element', 'foo', '#selfClosing'],
              ['TextAttribute', 'some-attr', ''],
              ['BoundAttribute', BindingType.Class, 'text-primary/80', 'expr'],
              [
                'BoundAttribute',
                BindingType.Class,
                'data-active:text-green-300/80',
                'expr2'
              ],
              [
                'BoundAttribute',
                BindingType.Class,
                "data-[size='large']:p-8",
                'expr3'
              ],
            ]);
      });

      test('should parse interpolated namespaced attributes without error', () {
        expect(humanizeHtml('<svg><a xlink:href="{{v}}"></a></svg>'), [
          ['Element', ':svg:svg'],
          ['Element', ':svg:a'],
          ['BoundAttribute', BindingType.Attribute, ':xlink:href', '{{ v }}'],
        ]);
      });

      test('should reject interpolated namespaced event attributes', () {
        expect(
            () => parseR3('<svg><a svg:onclick="{{v}}"></a></svg>'),
            throwsMsg(RegExp(
                r"Binding to event attribute 'svg:onclick' is disallowed for security reasons, please use \(click\)=\.\.\.")));
      });

      test('should ignore raw attributes starting with a colon', () {
        expect(
            humanizeHtml('<div :xlink:href="val" :onclick="handler"></div>',
                ignoreError: true),
            [
              ['Element', 'div']
            ]);
      });
    });

    group('animation bindings', () {
      test('should support animate.enter', () {
        expect(humanizeHtml('<div animate.enter="foo"></div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'animate.enter', 'foo'],
        ]);
        expect(humanizeHtml("<div [animate.enter]=\"['foo', 'bar']\"></div>"), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Animation, 'animate.enter', '["foo", "bar"]'],
        ]);
        expect(humanizeHtml(r'<div (animate.enter)="animateFn($event)"></div>'), [
          ['Element', 'div'],
          [
            'BoundEvent',
            ParsedEventType.Animation,
            'animate.enter',
            null,
            r'animateFn($event)'
          ],
        ]);
      });

      test('should support animate.leave', () {
        expect(humanizeHtml('<div animate.leave="foo"></div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'animate.leave', 'foo'],
        ]);
        expect(humanizeHtml("<div [animate.leave]=\"['foo', 'bar']\"></div>"), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.Animation, 'animate.leave', '["foo", "bar"]'],
        ]);
        expect(humanizeHtml(r'<div (animate.leave)="animateFn($event)"></div>'), [
          ['Element', 'div'],
          [
            'BoundEvent',
            ParsedEventType.Animation,
            'animate.leave',
            null,
            r'animateFn($event)'
          ],
        ]);
        expect(humanizeHtml('<div (animateXYZ)="animateFn()"></div>'), [
          ['Element', 'div'],
          ['BoundEvent', ParsedEventType.Regular, 'animateXYZ', null, 'animateFn()'],
        ]);
      });

      test('should parse legacy animation property bindings', () {
        expect(humanizeHtml('<div [@trigger]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.LegacyAnimation, 'trigger', 'v'],
        ]);
      });

      test('should parse legacy animation literal attributes', () {
        expect(humanizeHtml('<div @trigger></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.LegacyAnimation, 'trigger', 'undefined'],
        ]);
      });
    });

    group('templates', () {
      test('should support * directives', () {
        expect(humanizeHtml('<div *ngIf></div>'), [
          ['Template'],
          ['TextAttribute', 'ngIf', ''],
          ['Element', 'div'],
        ]);
      });

      test('should support <ng-template>', () {
        expect(humanizeHtml('<ng-template></ng-template>'), [
          ['Template']
        ]);
      });

      test('should support <ng-template> regardless the namespace', () {
        expect(humanizeHtml('<svg><ng-template></ng-template></svg>'), [
          ['Element', ':svg:svg'],
          ['Template'],
        ]);
      });

      test('should support <ng-template> with structural directive', () {
        expect(humanizeHtml('<ng-template *ngIf="true"></ng-template>'), [
          ['Template'],
          ['BoundAttribute', BindingType.Property, 'ngIf', 'true'],
          ['Template'],
        ]);
        final res = parseR3('<ng-template *ngIf="true"></ng-template>');
        final outer = res.nodes[0] as t.Template;
        expect(outer.tagName, isNull);
        expect((outer.children[0] as t.Template).tagName, 'ng-template');
      });

      test('should keep the tag name of elements with structural directives', () {
        final outer = parseR3('<div *ngIf="c"></div>').nodes[0] as t.Template;
        expect(outer.tagName, 'div');
      });

      test('should support reference via #...', () {
        expect(humanizeHtml('<ng-template #a></ng-template>'), [
          ['Template'],
          ['Reference', 'a', ''],
        ]);
      });

      test('should support reference via ref-...', () {
        expect(humanizeHtml('<ng-template ref-a></ng-template>'), [
          ['Template'],
          ['Reference', 'a', ''],
        ]);
      });

      test('should report an error if a reference is used multiple times on the same template',
          () {
        expect(() => parseR3('<ng-template #a #a></ng-template>'),
            throwsMsg('Reference "#a" is defined more than once'));
      });

      test('should parse variables via let-...', () {
        expect(humanizeHtml('<ng-template let-a="b"></ng-template>'), [
          ['Template'],
          ['Variable', 'a', 'b'],
        ]);
      });

      test('should keep an empty value for let- variables without a value', () {
        expect(humanizeHtml('<ng-template let-a></ng-template>'), [
          ['Template'],
          ['Variable', 'a', ''],
        ]);
      });

      test('should parse attributes', () {
        expect(humanizeHtml('<ng-template k1="v1" k2="v2"></ng-template>'), [
          ['Template'],
          ['TextAttribute', 'k1', 'v1'],
          ['TextAttribute', 'k2', 'v2'],
        ]);
      });

      test('should parse bound attributes', () {
        expect(humanizeHtml('<ng-template [k1]="v1" [k2]="v2"></ng-template>'), [
          ['Template'],
          ['BoundAttribute', BindingType.Property, 'k1', 'v1'],
          ['BoundAttribute', BindingType.Property, 'k2', 'v2'],
        ]);
      });
    });

    group('inline templates', () {
      test('should support attribute and bound attributes', () {
        expect(humanizeHtml('<div *ngFor="let item of items"></div>'), [
          ['Template'],
          ['TextAttribute', 'ngFor', ''],
          ['BoundAttribute', BindingType.Property, 'ngForOf', 'items'],
          ['Variable', 'item', r'$implicit'],
          ['Element', 'div'],
        ]);
        expect(humanizeHtml('<div *ngFor="item of items"></div>'), [
          ['Template'],
          ['BoundAttribute', BindingType.Property, 'ngFor', 'item'],
          ['BoundAttribute', BindingType.Property, 'ngForOf', 'items'],
          ['Element', 'div'],
        ]);
      });

      test('should parse variables via let ...', () {
        expect(humanizeHtml('<div *ngIf="let a=b"></div>'), [
          ['Template'],
          ['TextAttribute', 'ngIf', ''],
          ['Variable', 'a', 'b'],
          ['Element', 'div'],
        ]);
      });

      test('should parse variables via as ...', () {
        expect(humanizeHtml('<div *ngIf="expr as local"></div>'), [
          ['Template'],
          ['BoundAttribute', BindingType.Property, 'ngIf', 'expr'],
          ['Variable', 'local', 'ngIf'],
          ['Element', 'div'],
        ]);
      });

      test('should parse microsyntax with trackBy and index', () {
        expect(
            humanizeHtml(
                '<li *ngFor="let item of items; trackBy: fn; let i = index"></li>'),
            [
              ['Template'],
              ['TextAttribute', 'ngFor', ''],
              ['BoundAttribute', BindingType.Property, 'ngForOf', 'items'],
              ['BoundAttribute', BindingType.Property, 'ngForTrackBy', 'fn'],
              ['Variable', 'item', r'$implicit'],
              ['Variable', 'i', 'index'],
              ['Element', 'li'],
            ]);
      });

      test('should report multiple template bindings on one element', () {
        expect(() => parseR3('<div *ngIf="a" *ngFor="let b of c"></div>'),
            throwsMsg('Can\'t have multiple template bindings on one element'));
      });
    });

    group('events', () {
      test('should parse bound events with a target', () {
        expect(humanizeHtml('<div (window:event)="v"></div>'), [
          ['Element', 'div'],
          ['BoundEvent', ParsedEventType.Regular, 'event', 'window', 'v'],
        ]);
      });

      test('should parse event names case sensitive', () {
        expect(humanizeHtml('<div (some-event)="v"></div>'), [
          ['Element', 'div'],
          ['BoundEvent', ParsedEventType.Regular, 'some-event', null, 'v'],
        ]);
        expect(humanizeHtml('<div (someEvent)="v"></div>'), [
          ['Element', 'div'],
          ['BoundEvent', ParsedEventType.Regular, 'someEvent', null, 'v'],
        ]);
      });

      test('should parse key events with modifiers', () {
        expect(humanizeHtml('<input (keydown.enter)="submit()">'), [
          ['Element', 'input'],
          ['BoundEvent', ParsedEventType.Regular, 'keydown.enter', null, 'submit()'],
        ]);
      });

      test('should parse bound events via on-', () {
        expect(humanizeHtml('<div on-event="v"></div>'), [
          ['Element', 'div'],
          ['BoundEvent', ParsedEventType.Regular, 'event', null, 'v'],
        ]);
      });

      test('should report missing event names in on- syntax', () {
        expect(() => parseR3('<div on-></div>'),
            throwsMsg('Event name is missing in binding'));
      });

      test('should parse bound events and properties via [(...)]', () {
        expect(humanizeHtml('<div [(prop)]="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', 'v'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, 'v'],
        ]);
      });

      test('should parse [(ngModel)]', () {
        expect(humanizeHtml('<input [(ngModel)]="name">'), [
          ['Element', 'input'],
          ['BoundAttribute', BindingType.TwoWay, 'ngModel', 'name'],
          ['BoundEvent', ParsedEventType.TwoWay, 'ngModelChange', null, 'name'],
        ]);
      });

      test('should parse \$any in a two-way binding', () {
        expect(humanizeHtml(r'<div [(prop)]="$any(v)"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', r'$any(v)'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, r'$any(v)'],
        ]);
      });

      test('should parse bound events and properties via bindon-', () {
        expect(humanizeHtml('<div bindon-prop="v"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', 'v'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, 'v'],
        ]);
      });

      test('should parse bound events and properties via [(...)] with non-null operator',
          () {
        expect(humanizeHtml('<div [(prop)]="v!"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', 'v!'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, 'v!'],
        ]);
      });

      test('should parse property reads bound via [(...)]', () {
        expect(humanizeHtml('<div [(prop)]="a.b.c"></div>'), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', 'a.b.c'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, 'a.b.c'],
        ]);
      });

      test('should parse keyed reads bound via [(...)]', () {
        expect(humanizeHtml("<div [(prop)]=\"a['b']['c']\"></div>"), [
          ['Element', 'div'],
          ['BoundAttribute', BindingType.TwoWay, 'prop', 'a["b"]["c"]'],
          ['BoundEvent', ParsedEventType.TwoWay, 'propChange', null, 'a["b"]["c"]'],
        ]);
      });

      test('should report assignments in two-way bindings', () {
        expect(() => parseR3('<div [(prop)]="v = 1"></div>'),
            throwsMsg('Bindings cannot contain assignments'));
      });

      test('should report pipes in two-way bindings', () {
        expect(() => parseR3('<div [(prop)]="v | pipe"></div>'),
            throwsMsg('Cannot have a pipe in an action expression'));
      });

      test('should report unsupported expressions in two-way bindings', () {
        const unsupportedExpressions = [
          'v + 1',
          'foo.bar?.baz',
          "foo.bar?.['baz']",
          'foo?.bar.baz[0]',
          'foo?.bar.baz[0].boo[0]',
          'foo?.bar.baz()',
          '(foo?.bar).baz',
          'true',
          '123',
          'a.b()',
          'v()',
          '[1, 2, 3]',
          '{a: 1, b: 2, c: 3}',
          'v === 1',
          'a || b',
          'a && b',
          'a ?? b',
          '!a',
          '!!a',
          'a ? b : c',
          r'$any(a || b)',
          r'this.$any(a)',
          r'$any(a, b)',
        ];
        for (final expression in unsupportedExpressions) {
          expect(() => parseR3('<div [(prop)]="$expression"></div>'),
              throwsMsg('Unsupported expression in a two-way binding'),
              reason: expression);
        }
        expect(() => parseR3('<div [(prop)]="(foo?.bar ?? bar).baz"></div>'),
            returnsNormally);
      });

      test('should report an error for assignments into non-null asserted expressions',
          () {
        expect(() => parseR3(r'<div (prop)="v! = $event"></div>'),
            throwsMsg("Unexpected token '=' at column 4"));
      });

      test('should report missing property names in bindon- syntax', () {
        expect(() => parseR3('<div bindon-></div>'),
            throwsMsg('Property name is missing in binding'));
      });

      test('should report an error on empty expression', () {
        expect(() => parseR3('<div (event)="">'),
            throwsMsg('Empty expressions are not allowed'));
        expect(() => parseR3('<div (event)="   ">'),
            throwsMsg('Empty expressions are not allowed'));
      });

      test('should parse bound animation events when event name is empty', () {
        expect(
            humanizeHtml(r'<div (@)="onAnimationEvent($event)"></div>',
                ignoreError: true),
            [
              ['Element', 'div'],
              [
                'BoundEvent',
                ParsedEventType.LegacyAnimation,
                '',
                null,
                r'onAnimationEvent($event)'
              ],
            ]);
        expect(() => parseR3('<div (@)></div>'),
            throwsMsg('Animation event name is missing in binding'));
      });

      test('should report invalid phase value of animation event', () {
        expect(
            () => parseR3('<div (@event.invalidPhase)></div>'),
            throwsMsg(
                'The provided animation output phase value "invalidphase" for "@event" is not supported (use start or done)'));
        expect(
            () => parseR3('<div (@event.)></div>'),
            throwsMsg(
                'The animation trigger output event (@event) is missing its phase value name (start or done are currently supported)'));
        expect(
            () => parseR3('<div (@event)></div>'),
            throwsMsg(
                'The animation trigger output event (@event) is missing its phase value name (start or done are currently supported)'));
      });

      test('should parse legacy animation events with a phase', () {
        final el = parseR3(r'<div (@trigger.done)="cb($event)"></div>').nodes[0]
            as t.Element;
        expect(el.outputs.single.type, ParsedEventType.LegacyAnimation);
        expect(el.outputs.single.name, 'trigger');
        expect(el.outputs.single.phase, 'done');
      });
    });

    group('variables', () {
      test('should report variables not on template elements', () {
        expect(() => parseR3('<div let-a-name="b"></div>'),
            throwsMsg('"let-" is only supported on ng-template elements.'));
      });

      test('should report missing variable names', () {
        expect(() => parseR3('<ng-template let-><ng-template>'),
            throwsMsg('Variable does not have a name'));
      });
    });

    group('references', () {
      test('should parse references via #...', () {
        expect(humanizeHtml('<div #a></div>'), [
          ['Element', 'div'],
          ['Reference', 'a', ''],
        ]);
      });

      test('should parse references with a value', () {
        expect(humanizeHtml('<form #f="ngForm"></form>'), [
          ['Element', 'form'],
          ['Reference', 'f', 'ngForm'],
        ]);
      });

      test('should parse references via ref-', () {
        expect(humanizeHtml('<div ref-a></div>'), [
          ['Element', 'div'],
          ['Reference', 'a', ''],
        ]);
      });

      test('should parse camel case references', () {
        expect(humanizeHtml('<div #someA></div>'), [
          ['Element', 'div'],
          ['Reference', 'someA', ''],
        ]);
      });

      test('should report invalid reference names', () {
        expect(() => parseR3('<div #a-b></div>'),
            throwsMsg('"-" is not allowed in reference names'));
      });

      test('should report missing reference names', () {
        expect(() => parseR3('<div #></div>'),
            throwsMsg('Reference does not have a name'));
      });

      test('should report an error if a reference is used multiple times on the same element',
          () {
        expect(() => parseR3('<div #a #a></div>'),
            throwsMsg('Reference "#a" is defined more than once'));
      });
    });

    group('literal attribute', () {
      test('should report missing animation trigger in @ syntax', () {
        expect(() => parseR3('<div @></div>'),
            throwsMsg('Animation trigger is missing'));
      });
    });

    group('ng-content', () {
      test('should parse ngContent without selector', () {
        expect(humanizeHtml('<ng-content></ng-content>'), [
          ['Content', '*']
        ]);
      });

      test('should parse ngContent with a specific selector', () {
        expect(humanizeHtml('<ng-content select="tag[attribute]"></ng-content>'), [
          ['Content', 'tag[attribute]'],
          ['TextAttribute', 'select', 'tag[attribute]'],
        ]);
      });

      test('should parse ngContent with a selector', () {
        final res = parseR3('<ng-content select="a"></ng-content>'
            '<ng-content></ng-content><ng-content select="b"></ng-content>');
        expect(humanize(res.nodes), [
          ['Content', 'a'],
          ['TextAttribute', 'select', 'a'],
          ['Content', '*'],
          ['Content', 'b'],
          ['TextAttribute', 'select', 'b'],
        ]);
        expect(res.ngContentSelectors, ['a', '*', 'b']);
      });

      test('should parse ngProjectAs as an attribute', () {
        expect(humanizeHtml('<ng-content ngProjectAs="a"></ng-content>'), [
          ['Content', '*'],
          ['TextAttribute', 'ngProjectAs', 'a'],
        ]);
      });

      test('should parse ngContent with children', () {
        expect(
            humanizeHtml('<ng-content><section>Root <div>Parent <span>Child</span>'
                '</div></section></ng-content>'),
            [
              ['Content', '*'],
              ['Element', 'section'],
              ['Text', 'Root '],
              ['Element', 'div'],
              ['Text', 'Parent '],
              ['Element', 'span'],
              ['Text', 'Child'],
            ]);
      });

      test('should mark self-closing ng-content', () {
        expect(humanizeHtml('<ng-content/>'), [
          ['Content', '*', '#selfClosing']
        ]);
      });
    });

    group('parser errors', () {
      test('should only report errors on the node on which the error occurred', () {
        final errors = parseR3('''
        <input (input)="foo(12#3)">
        <button (click)="bar()"></button>
        <span (mousedown)="baz()"></span>
      ''', ignoreError: true).errors;
        expect(errors.length, 3);
        expect(errors[0].msg, contains('Parser Error: Missing expected )'));
        expect(errors[1].msg, contains('Invalid character [#]'));
        expect(errors[2].msg, contains("Unexpected token ')'"));
      });

      test('should report parsing errors on the specific interpolated expressions', () {
        final errors = parseR3('''
          bunch of text bunch of text bunch of text bunch of text bunch of text bunch of text
          bunch of text bunch of text bunch of text bunch of text

          {{foo[0}} bunch of text bunch of text bunch of text bunch of text {{.bar}}

          bunch of text
          bunch of text
          bunch of text
          bunch of text
          bunch of text {{one + #two + baz}}
        ''', ignoreError: true).errors;
        expect(errors.map((e) => e.span.toString()).toList(), [
          '{{foo[0}}',
          '{{.bar}}',
          '{{one + #two + baz}}',
        ]);
        expect(errors[0].msg,
            contains('Missing expected ] at the end of the expression [foo[0]'));
        expect(errors[1].msg, contains('Unexpected token . at column 1 in [.bar]'));
        expect(
            errors[2].msg,
            contains(
                'Private identifiers are not supported. Unexpected private identifier: '
                '#two at column 7 in [one + #two + baz]'));
      });
    });

    group('<script> and <style> elements', () {
      test('should ignore <script> elements', () {
        expect(humanizeHtml('<script></script>a'), [
          ['Text', 'a']
        ]);
      });

      test('should ignore <script> elements inherited into custom namespaces', () {
        expect(
            humanizeHtml(
                '<xhtml:div xmlns:xhtml="http://www.w3.org/1999/xhtml"><script [textContent]="evil"></script><span>safe</span></xhtml:div>'),
            [
              ['Element', ':xhtml:div'],
              ['TextAttribute', ':xmlns:xhtml', 'http://www.w3.org/1999/xhtml'],
              ['Element', ':xhtml:span'],
              ['Text', 'safe'],
            ]);
      });

      test('should ignore <style> elements', () {
        expect(humanizeHtml('<style></style>a'), [
          ['Text', 'a']
        ]);
      });

      test('should collect inline styles', () {
        final res = parseR3('<style>.a {color: red}</style><div></div>');
        expect(res.styles, ['.a {color: red}']);
      });

      test('should not ignore namespaced SVG <style> elements', () {
        expect(humanizeHtml('<svg><style>.a { fill: none; }</style></svg>'), [
          ['Element', ':svg:svg'],
          ['Element', ':svg:style'],
          ['Text', '.a { fill: none; }'],
        ]);
      });
    });

    group('<link rel="stylesheet">', () {
      test('should keep <link rel="stylesheet"> elements if they have an absolute url',
          () {
        expect(humanizeHtml('<link rel="stylesheet" href="http://someurl">'), [
          ['Element', 'link'],
          ['TextAttribute', 'rel', 'stylesheet'],
          ['TextAttribute', 'href', 'http://someurl'],
        ]);
        expect(humanizeHtml('<link REL="stylesheet" href="http://someurl">'), [
          ['Element', 'link'],
          ['TextAttribute', 'REL', 'stylesheet'],
          ['TextAttribute', 'href', 'http://someurl'],
        ]);
      });

      test('should keep <link rel="stylesheet"> elements if they have no uri', () {
        expect(humanizeHtml('<link rel="stylesheet">'), [
          ['Element', 'link'],
          ['TextAttribute', 'rel', 'stylesheet'],
        ]);
        expect(humanizeHtml('<link REL="stylesheet">'), [
          ['Element', 'link'],
          ['TextAttribute', 'REL', 'stylesheet'],
        ]);
      });

      test('should ignore <link rel="stylesheet"> elements if they have a relative uri',
          () {
        expect(humanizeHtml('<link rel="stylesheet" href="./other.css">'), isEmpty);
        expect(humanizeHtml('<link REL="stylesheet" HREF="./other.css">'), isEmpty);
        expect(parseR3('<link rel="stylesheet" href="./other.css">').styleUrls,
            ['./other.css']);
      });
    });

    group('ngNonBindable', () {
      test('should ignore bindings on children of elements with ngNonBindable', () {
        expect(humanizeHtml('<div ngNonBindable>{{b}}</div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'ngNonBindable', ''],
          ['Text', '{{b}}'],
        ]);
      });

      test('should keep nested children of elements with ngNonBindable', () {
        expect(humanizeHtml('<div ngNonBindable><span>{{b}}</span></div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'ngNonBindable', ''],
          ['Element', 'span'],
          ['Text', '{{b}}'],
        ]);
      });

      test('should ignore <script> elements inside of elements with ngNonBindable', () {
        expect(humanizeHtml('<div ngNonBindable><script></script>a</div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'ngNonBindable', ''],
          ['Text', 'a'],
        ]);
      });

      test('should ignore custom-namespaced <script> elements inside of elements with ngNonBindable',
          () {
        expect(
            humanizeHtml(
                '<foo:div ngNonBindable><script>evil</script><span>safe</span></foo:div>'),
            [
              ['Element', ':foo:div'],
              ['TextAttribute', 'ngNonBindable', ''],
              ['Element', ':foo:span'],
              ['Text', 'safe'],
            ]);
      });

      test('should ignore <style> elements inside of elements with ngNonBindable', () {
        expect(humanizeHtml('<div ngNonBindable><style></style>a</div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'ngNonBindable', ''],
          ['Text', 'a'],
        ]);
      });

      test('should convert &ngsp; to a space inside elements with ngNonBindable', () {
        expect(
            humanize(parseR3('<pre ngNonBindable>a&ngsp;b</pre>',
                    preserveWhitespaces: true)
                .nodes),
            [
              ['Element', 'pre'],
              ['TextAttribute', 'ngNonBindable', ''],
              ['Text', 'a b'],
            ]);
      });

      test('should ignore <link rel="stylesheet"> elements inside of elements with ngNonBindable',
          () {
        expect(humanizeHtml('<div ngNonBindable><link rel="stylesheet">a</div>'), [
          ['Element', 'div'],
          ['TextAttribute', 'ngNonBindable', ''],
          ['Text', 'a'],
        ]);
      });
    });
  });
}
