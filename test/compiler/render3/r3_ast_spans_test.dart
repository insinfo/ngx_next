// Ported from angular/packages/compiler/test/render3/r3_ast_spans_spec.ts (ICU cases omitted:
// they require the i18n meta pass, see TODO(i18n)) plus a subset of
// angular/packages/compiler/test/render3/r3_ast_absolute_span_spec.ts.

import 'package:ngx_next/src/compiler/expression_parser/ast.dart' as e;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as t;
import 'package:test/test.dart';

import 'util.dart';

class R3AstSourceSpans implements t.Visitor<void> {
  final List<List<Object?>> result = [];

  @override
  void visitElement(t.Element element) {
    result.add([
      'Element',
      humanizeSpan(element.sourceSpan),
      humanizeSpan(element.startSourceSpan),
      humanizeSpan(element.endSourceSpan),
    ]);
    _visitAll([
      element.attributes,
      element.inputs,
      element.outputs,
      element.references,
      element.children,
    ]);
  }

  @override
  void visitTemplate(t.Template template) {
    result.add([
      'Template',
      humanizeSpan(template.sourceSpan),
      humanizeSpan(template.startSourceSpan),
      humanizeSpan(template.endSourceSpan),
    ]);
    _visitAll([
      template.attributes,
      template.inputs,
      template.outputs,
      template.templateAttrs,
      template.references,
      template.variables,
      template.children,
    ]);
  }

  @override
  void visitContent(t.Content content) {
    result.add(['Content', humanizeSpan(content.sourceSpan)]);
    _visitAll([content.attributes, content.children]);
  }

  @override
  void visitContentBlock(t.ContentBlock block) {
    result.add([
      'ContentBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitVariable(t.Variable variable) {
    result.add([
      'Variable',
      humanizeSpan(variable.sourceSpan),
      humanizeSpan(variable.keySpan),
      humanizeSpan(variable.valueSpan),
    ]);
  }

  @override
  void visitReference(t.Reference reference) {
    result.add([
      'Reference',
      humanizeSpan(reference.sourceSpan),
      humanizeSpan(reference.keySpan),
      humanizeSpan(reference.valueSpan),
    ]);
  }

  @override
  void visitTextAttribute(t.TextAttribute attribute) {
    result.add([
      'TextAttribute',
      humanizeSpan(attribute.sourceSpan),
      humanizeSpan(attribute.keySpan),
      humanizeSpan(attribute.valueSpan),
    ]);
  }

  @override
  void visitBoundAttribute(t.BoundAttribute attribute) {
    result.add([
      'BoundAttribute',
      humanizeSpan(attribute.sourceSpan),
      humanizeSpan(attribute.keySpan),
      humanizeSpan(attribute.valueSpan),
    ]);
  }

  @override
  void visitBoundEvent(t.BoundEvent event) {
    result.add([
      'BoundEvent',
      humanizeSpan(event.sourceSpan),
      humanizeSpan(event.keySpan),
      humanizeSpan(event.handlerSpan),
    ]);
  }

  @override
  void visitText(t.Text text) {
    result.add(['Text', humanizeSpan(text.sourceSpan)]);
  }

  @override
  void visitBoundText(t.BoundText text) {
    result.add(['BoundText', humanizeSpan(text.sourceSpan)]);
  }

  @override
  void visitIcu(t.Icu icu) {
    result.add(['Icu', humanizeSpan(icu.sourceSpan)]);
  }

  @override
  void visitDeferredBlock(t.DeferredBlock deferred) {
    result.add([
      'DeferredBlock',
      humanizeSpan(deferred.sourceSpan),
      humanizeSpan(deferred.startSourceSpan),
      humanizeSpan(deferred.endSourceSpan),
    ]);
    deferred.visitAll(this);
  }

  @override
  void visitSwitchBlock(t.SwitchBlock block) {
    result.add([
      'SwitchBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.groups]);
    block.exhaustiveCheck?.visit<void>(this);
  }

  @override
  void visitSwitchBlockCase(t.SwitchBlockCase block) {
    result.add([
      'SwitchBlockCase',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
  }

  @override
  void visitSwitchBlockCaseGroup(t.SwitchBlockCaseGroup block) {
    result.add([
      'SwitchBlockCaseGroup',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
    _visitAll([block.cases, block.children]);
  }

  @override
  void visitSwitchExhaustiveCheck(t.SwitchExhaustiveCheck block) {
    result.add([
      'SwitchExhaustiveCheck',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
  }

  @override
  void visitForLoopBlock(t.ForLoopBlock block) {
    result.add([
      'ForLoopBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    visitVariable(block.item);
    _visitAll([block.contextVariables]);
    _visitAll([block.children]);
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(t.ForLoopBlockEmpty block) {
    result.add([
      'ForLoopBlockEmpty',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitIfBlock(t.IfBlock block) {
    result.add([
      'IfBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.branches]);
  }

  @override
  void visitIfBlockBranch(t.IfBlockBranch block) {
    result.add([
      'IfBlockBranch',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
    if (block.expressionAlias != null) {
      visitVariable(block.expressionAlias!);
    }
    _visitAll([block.children]);
  }

  @override
  void visitBoundaryBlock(t.BoundaryBlock block) {
    result.add([
      'BoundaryBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.children, block.errorBlocks]);
  }

  @override
  void visitBoundaryErrorBlock(t.BoundaryErrorBlock block) {
    result.add([
      'BoundaryErrorBlock',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitDeferredTrigger(t.DeferredTrigger trigger) {
    final String name;
    if (trigger is t.BoundDeferredTrigger) {
      name = 'BoundDeferredTrigger';
    } else if (trigger is t.ImmediateDeferredTrigger) {
      name = 'ImmediateDeferredTrigger';
    } else if (trigger is t.HoverDeferredTrigger) {
      name = 'HoverDeferredTrigger';
    } else if (trigger is t.IdleDeferredTrigger) {
      name = 'IdleDeferredTrigger';
    } else if (trigger is t.TimerDeferredTrigger) {
      name = 'TimerDeferredTrigger';
    } else if (trigger is t.InteractionDeferredTrigger) {
      name = 'InteractionDeferredTrigger';
    } else if (trigger is t.ViewportDeferredTrigger) {
      name = 'ViewportDeferredTrigger';
    } else if (trigger is t.NeverDeferredTrigger) {
      name = 'NeverDeferredTrigger';
    } else {
      throw StateError('Unknown trigger');
    }
    result.add([name, humanizeSpan(trigger.sourceSpan)]);
  }

  @override
  void visitDeferredBlockPlaceholder(t.DeferredBlockPlaceholder block) {
    result.add([
      'DeferredBlockPlaceholder',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitDeferredBlockError(t.DeferredBlockError block) {
    result.add([
      'DeferredBlockError',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitDeferredBlockLoading(t.DeferredBlockLoading block) {
    result.add([
      'DeferredBlockLoading',
      humanizeSpan(block.sourceSpan),
      humanizeSpan(block.startSourceSpan),
      humanizeSpan(block.endSourceSpan),
    ]);
    _visitAll([block.children]);
  }

  @override
  void visitUnknownBlock(t.UnknownBlock block) {
    result.add(['UnknownBlock', humanizeSpan(block.sourceSpan)]);
  }

  @override
  void visitLetDeclaration(t.LetDeclaration decl) {
    result.add([
      'LetDeclaration',
      humanizeSpan(decl.sourceSpan),
      humanizeSpan(decl.nameSpan),
      humanizeSpan(decl.valueSpan),
    ]);
  }

  void _visitAll(List<List<t.Node>> nodes) {
    for (final node in nodes) {
      t.r3VisitAll(this, node);
    }
  }
}

String humanizeSpan(ParseSourceSpan? span) => span == null ? '<empty>' : span.toString();

List<List<Object?>> spansFromHtml(String html) {
  final humanizer = R3AstSourceSpans();
  t.r3VisitAll(humanizer, parseR3(html).nodes);
  return humanizer.result;
}

void main() {
  group('R3 AST source spans', () {
    group('nodes without binding', () {
      test('is correct for text nodes', () {
        expect(spansFromHtml('a'), [
          ['Text', 'a']
        ]);
      });

      test('is correct for elements with attributes', () {
        expect(spansFromHtml('<div a="b"></div>'), [
          ['Element', '<div a="b"></div>', '<div a="b">', '</div>'],
          ['TextAttribute', 'a="b"', 'a', 'b'],
        ]);
      });

      test('is correct for elements with attributes without value', () {
        expect(spansFromHtml('<div a></div>'), [
          ['Element', '<div a></div>', '<div a>', '</div>'],
          ['TextAttribute', 'a', 'a', '<empty>'],
        ]);
      });

      test('is correct for self-closing elements with trailing whitespace', () {
        expect(spansFromHtml('<input />\n  <span>\n</span>'), [
          ['Element', '<input />', '<input />', '<input />'],
          ['Element', '<span>\n</span>', '<span>', '</span>'],
        ]);
      });
    });

    group('bound text nodes', () {
      test('is correct for bound text nodes', () {
        expect(spansFromHtml('{{a}}'), [
          ['BoundText', '{{a}}']
        ]);
      });
    });

    group('bound attributes', () {
      test('is correct for bound properties', () {
        expect(spansFromHtml('<div [someProp]="v"></div>'), [
          ['Element', '<div [someProp]="v"></div>', '<div [someProp]="v">', '</div>'],
          ['BoundAttribute', '[someProp]="v"', 'someProp', 'v'],
        ]);
      });

      test('is correct for bound properties without value', () {
        expect(spansFromHtml('<div [someProp]></div>'), [
          ['Element', '<div [someProp]></div>', '<div [someProp]>', '</div>'],
          ['BoundAttribute', '[someProp]', 'someProp', '<empty>'],
        ]);
      });

      test('is correct for bound properties via bind- ', () {
        expect(spansFromHtml('<div bind-prop="v"></div>'), [
          ['Element', '<div bind-prop="v"></div>', '<div bind-prop="v">', '</div>'],
          ['BoundAttribute', 'bind-prop="v"', 'prop', 'v'],
        ]);
      });

      test('is correct for bound properties via {{...}}', () {
        expect(spansFromHtml('<div prop="{{v}}"></div>'), [
          ['Element', '<div prop="{{v}}"></div>', '<div prop="{{v}}">', '</div>'],
          ['BoundAttribute', 'prop="{{v}}"', 'prop', '{{v}}'],
        ]);
      });

      test('is correct for bound properties via data-', () {
        expect(spansFromHtml('<div data-prop="{{v}}"></div>'), [
          ['Element', '<div data-prop="{{v}}"></div>', '<div data-prop="{{v}}">', '</div>'],
          ['BoundAttribute', 'data-prop="{{v}}"', 'data-prop', '{{v}}'],
        ]);
      });

      test('is correct for bound properties via @', () {
        expect(spansFromHtml('<div bind-@animation="v"></div>'), [
          ['Element', '<div bind-@animation="v"></div>', '<div bind-@animation="v">', '</div>'],
          ['BoundAttribute', 'bind-@animation="v"', 'animation', 'v'],
        ]);
      });

      test('is correct for bound properties via animation-', () {
        expect(spansFromHtml('<div bind-animate-animationName="v"></div>'), [
          [
            'Element',
            '<div bind-animate-animationName="v"></div>',
            '<div bind-animate-animationName="v">',
            '</div>',
          ],
          ['BoundAttribute', 'bind-animate-animationName="v"', 'animationName', 'v'],
        ]);
      });

      test('is correct for bound properties via @ without value', () {
        expect(spansFromHtml('<div @animation></div>'), [
          ['Element', '<div @animation></div>', '<div @animation>', '</div>'],
          ['BoundAttribute', '@animation', 'animation', '<empty>'],
        ]);
      });

      test('should not throw off span of value in bound attribute when leading spaces are present',
          () {
        void assertValueSpan(String template, int start, int end) {
          final boundAttribute = (parseR3(template).nodes[0] as t.Element).inputs[0];
          final span = (boundAttribute.value as e.ASTWithSource).ast.sourceSpan;
          expect(span.start, start);
          expect(span.end, end);
        }

        assertValueSpan('<a [b]="helloWorld"></a>', 8, 18);
        assertValueSpan('<a [b]=" helloWorld"></a>', 9, 19);
        assertValueSpan('<a [b]="  helloWorld"></a>', 10, 20);
        assertValueSpan('<a [b]="   helloWorld"></a>', 11, 21);
        assertValueSpan('<a [b]="    helloWorld"></a>', 12, 22);
        assertValueSpan(
            '<a [b]="                                          helloWorld"></a>', 50, 60);
      });

      test('should not throw off span of value in template attribute when leading spaces are present',
          () {
        void assertValueSpan(String template, int start, int end) {
          final attr = (parseR3(template).nodes[0] as t.Template).templateAttrs[0]
              as t.BoundAttribute;
          final span = (attr.value as e.ASTWithSource).ast.sourceSpan;
          expect(span.start, start);
          expect(span.end, end);
        }

        assertValueSpan('<ng-container *ngTemplateOutlet="helloWorld"/>', 33, 43);
        assertValueSpan('<ng-container *ngTemplateOutlet=" helloWorld"/>', 34, 44);
        assertValueSpan('<ng-container *ngTemplateOutlet="  helloWorld"/>', 35, 45);
        assertValueSpan('<ng-container *ngTemplateOutlet="   helloWorld"/>', 36, 46);
        assertValueSpan('<ng-container *ngTemplateOutlet="    helloWorld"/>', 37, 47);
        assertValueSpan(
            '<ng-container *ngTemplateOutlet="                    helloWorld"/>', 53, 63);
      });
    });

    group('templates', () {
      test('is correct for * directives', () {
        expect(spansFromHtml('<div *ngIf></div>'), [
          ['Template', '<div *ngIf></div>', '<div *ngIf>', '</div>'],
          ['TextAttribute', 'ngIf', 'ngIf', '<empty>'],
          ['Element', '<div *ngIf></div>', '<div *ngIf>', '</div>'],
        ]);
      });

      test('is correct for <ng-template>', () {
        expect(spansFromHtml('<ng-template></ng-template>'), [
          ['Template', '<ng-template></ng-template>', '<ng-template>', '</ng-template>'],
        ]);
      });

      test('is correct for reference via #...', () {
        expect(spansFromHtml('<ng-template #a></ng-template>'), [
          ['Template', '<ng-template #a></ng-template>', '<ng-template #a>', '</ng-template>'],
          ['Reference', '#a', 'a', '<empty>'],
        ]);
      });

      test('is correct for reference with name', () {
        expect(spansFromHtml('<ng-template #a="b"></ng-template>'), [
          [
            'Template',
            '<ng-template #a="b"></ng-template>',
            '<ng-template #a="b">',
            '</ng-template>'
          ],
          ['Reference', '#a="b"', 'a', 'b'],
        ]);
      });

      test('is correct for data-ref-... attribute', () {
        expect(spansFromHtml('<ng-template data-ref-a></ng-template>'), [
          [
            'Template',
            '<ng-template data-ref-a></ng-template>',
            '<ng-template data-ref-a>',
            '</ng-template>'
          ],
          ['TextAttribute', 'data-ref-a', 'data-ref-a', '<empty>'],
        ]);
      });

      test('is correct for variables via let-...', () {
        expect(spansFromHtml('<ng-template let-a="b"></ng-template>'), [
          [
            'Template',
            '<ng-template let-a="b"></ng-template>',
            '<ng-template let-a="b">',
            '</ng-template>'
          ],
          ['Variable', 'let-a="b"', 'a', 'b'],
        ]);
      });

      test('is correct for bound attributes', () {
        expect(spansFromHtml('<ng-template [k1]="v1"></ng-template>'), [
          [
            'Template',
            '<ng-template [k1]="v1"></ng-template>',
            '<ng-template [k1]="v1">',
            '</ng-template>'
          ],
          ['BoundAttribute', '[k1]="v1"', 'k1', 'v1'],
        ]);
      });
    });

    group('inline templates', () {
      test('is correct for attribute and bound attributes', () {
        expect(spansFromHtml('<div *ngFor="let item of items"></div>'), [
          [
            'Template',
            '<div *ngFor="let item of items"></div>',
            '<div *ngFor="let item of items">',
            '</div>'
          ],
          ['TextAttribute', 'ngFor', 'ngFor', '<empty>'],
          ['BoundAttribute', 'of items', 'of', 'items'],
          ['Variable', 'let item ', 'item', '<empty>'],
          [
            'Element',
            '<div *ngFor="let item of items"></div>',
            '<div *ngFor="let item of items">',
            '</div>'
          ],
        ]);
        expect(spansFromHtml('<div *ngFor="item of items"></div>'), [
          ['Template', '<div *ngFor="item of items"></div>', '<div *ngFor="item of items">', '</div>'],
          ['BoundAttribute', 'ngFor="item ', 'ngFor', 'item'],
          ['BoundAttribute', 'of items', 'of', 'items'],
          ['Element', '<div *ngFor="item of items"></div>', '<div *ngFor="item of items">', '</div>'],
        ]);
        expect(spansFromHtml('<div *ngFor="let item of items; trackBy: trackByFn"></div>'), [
          [
            'Template',
            '<div *ngFor="let item of items; trackBy: trackByFn"></div>',
            '<div *ngFor="let item of items; trackBy: trackByFn">',
            '</div>',
          ],
          ['TextAttribute', 'ngFor', 'ngFor', '<empty>'],
          ['BoundAttribute', 'of items; ', 'of', 'items'],
          ['BoundAttribute', 'trackBy: trackByFn', 'trackBy', 'trackByFn'],
          ['Variable', 'let item ', 'item', '<empty>'],
          [
            'Element',
            '<div *ngFor="let item of items; trackBy: trackByFn"></div>',
            '<div *ngFor="let item of items; trackBy: trackByFn">',
            '</div>',
          ],
        ]);
      });

      test('is correct for variables via let ...', () {
        expect(spansFromHtml('<div *ngIf="let a=b"></div>'), [
          ['Template', '<div *ngIf="let a=b"></div>', '<div *ngIf="let a=b">', '</div>'],
          ['TextAttribute', 'ngIf', 'ngIf', '<empty>'],
          ['Variable', 'let a=b', 'a', 'b'],
          ['Element', '<div *ngIf="let a=b"></div>', '<div *ngIf="let a=b">', '</div>'],
        ]);
      });

      test('is correct for variables via as ...', () {
        expect(spansFromHtml('<div *ngIf="expr as local"></div>'), [
          ['Template', '<div *ngIf="expr as local"></div>', '<div *ngIf="expr as local">', '</div>'],
          ['BoundAttribute', 'ngIf="expr ', 'ngIf', 'expr'],
          ['Variable', 'ngIf="expr as local', 'local', 'ngIf'],
          ['Element', '<div *ngIf="expr as local"></div>', '<div *ngIf="expr as local">', '</div>'],
        ]);
      });
    });

    group('events', () {
      test('is correct for event names case sensitive', () {
        expect(spansFromHtml('<div (someEvent)="v"></div>'), [
          ['Element', '<div (someEvent)="v"></div>', '<div (someEvent)="v">', '</div>'],
          ['BoundEvent', '(someEvent)="v"', 'someEvent', 'v'],
        ]);
      });

      test('is correct for bound events via on-', () {
        expect(spansFromHtml('<div on-event="v"></div>'), [
          ['Element', '<div on-event="v"></div>', '<div on-event="v">', '</div>'],
          ['BoundEvent', 'on-event="v"', 'event', 'v'],
        ]);
      });

      test('is correct for text attribute via data-on-', () {
        expect(spansFromHtml('<div data-on-event="v"></div>'), [
          ['Element', '<div data-on-event="v"></div>', '<div data-on-event="v">', '</div>'],
          ['TextAttribute', 'data-on-event="v"', 'data-on-event', 'v'],
        ]);
      });

      test('is correct for bound events and properties via [(...)]', () {
        expect(spansFromHtml('<div [(prop)]="v"></div>'), [
          ['Element', '<div [(prop)]="v"></div>', '<div [(prop)]="v">', '</div>'],
          ['BoundAttribute', '[(prop)]="v"', 'prop', 'v'],
          ['BoundEvent', '[(prop)]="v"', 'prop', 'v'],
        ]);
      });

      test('is correct for bound events and properties via bindon-', () {
        expect(spansFromHtml('<div bindon-prop="v"></div>'), [
          ['Element', '<div bindon-prop="v"></div>', '<div bindon-prop="v">', '</div>'],
          ['BoundAttribute', 'bindon-prop="v"', 'prop', 'v'],
          ['BoundEvent', 'bindon-prop="v"', 'prop', 'v'],
        ]);
      });

      test('is correct for bound events via @', () {
        expect(spansFromHtml('<div (@name.done)="v"></div>'), [
          ['Element', '<div (@name.done)="v"></div>', '<div (@name.done)="v">', '</div>'],
          ['BoundEvent', '(@name.done)="v"', 'name.done', 'v'],
        ]);
      });
    });

    group('references', () {
      test('is correct for references via #...', () {
        expect(spansFromHtml('<div #a></div>'), [
          ['Element', '<div #a></div>', '<div #a>', '</div>'],
          ['Reference', '#a', 'a', '<empty>'],
        ]);
      });

      test('is correct for references with name', () {
        expect(spansFromHtml('<div #a="b"></div>'), [
          ['Element', '<div #a="b"></div>', '<div #a="b">', '</div>'],
          ['Reference', '#a="b"', 'a', 'b'],
        ]);
      });

      test('is correct for references via ref-', () {
        expect(spansFromHtml('<div ref-a></div>'), [
          ['Element', '<div ref-a></div>', '<div ref-a>', '</div>'],
          ['Reference', 'ref-a', 'a', '<empty>'],
        ]);
      });
    });

    group('deferred blocks', () {
      test('is correct for deferred blocks', () {
        const html =
            '@defer (when isVisible() && foo; on hover(button), timer(10s), idle, immediate, '
            'interaction(button), viewport(container); prefetch on immediate; '
            'prefetch when isDataLoaded(); hydrate on interaction; hydrate when isVisible(); hydrate on timer(1200)) {<calendar-cmp [date]="current"/>}'
            '@loading (minimum 1s; after 100ms) {Loading...}'
            '@placeholder (minimum 500) {Placeholder content!}'
            '@error {Loading failed :(}';
        expect(spansFromHtml(html), [
          [
            'DeferredBlock',
            html,
            '@defer (when isVisible() && foo; on hover(button), timer(10s), idle, immediate, interaction(button), viewport(container); prefetch on immediate; prefetch when isDataLoaded(); hydrate on interaction; hydrate when isVisible(); hydrate on timer(1200)) {',
            '}',
          ],
          ['InteractionDeferredTrigger', 'hydrate on interaction'],
          ['BoundDeferredTrigger', 'hydrate when isVisible()'],
          ['TimerDeferredTrigger', 'hydrate on timer(1200)'],
          ['BoundDeferredTrigger', 'when isVisible() && foo'],
          ['HoverDeferredTrigger', 'on hover(button)'],
          ['TimerDeferredTrigger', 'timer(10s)'],
          ['IdleDeferredTrigger', 'idle'],
          ['ImmediateDeferredTrigger', 'immediate'],
          ['InteractionDeferredTrigger', 'interaction(button)'],
          ['ViewportDeferredTrigger', 'viewport(container)'],
          ['ImmediateDeferredTrigger', 'prefetch on immediate'],
          ['BoundDeferredTrigger', 'prefetch when isDataLoaded()'],
          [
            'Element',
            '<calendar-cmp [date]="current"/>',
            '<calendar-cmp [date]="current"/>',
            '<calendar-cmp [date]="current"/>',
          ],
          ['BoundAttribute', '[date]="current"', 'date', 'current'],
          [
            'DeferredBlockPlaceholder',
            '@placeholder (minimum 500) {Placeholder content!}',
            '@placeholder (minimum 500) {',
            '}',
          ],
          ['Text', 'Placeholder content!'],
          [
            'DeferredBlockLoading',
            '@loading (minimum 1s; after 100ms) {Loading...}',
            '@loading (minimum 1s; after 100ms) {',
            '}',
          ],
          ['Text', 'Loading...'],
          ['DeferredBlockError', '@error {Loading failed :(}', '@error {', '}'],
          ['Text', 'Loading failed :('],
        ]);
      });
    });

    group('switch blocks', () {
      test('is correct for switch blocks', () {
        const html = '@switch (cond.kind) {'
            '@case (x()) {X case}'
            "@case ('hello') {Y case}"
            '@case (42) {Z case}'
            '@default {No case matched}'
            '}';
        expect(spansFromHtml(html), [
          ['SwitchBlock', html, '@switch (cond.kind) {', '}'],
          ['SwitchBlockCaseGroup', '@case (x()) {X case}', '@case (x()) {'],
          ['SwitchBlockCase', '@case (x()) {X case}', '@case (x()) {'],
          ['Text', 'X case'],
          ['SwitchBlockCaseGroup', "@case ('hello') {Y case}", "@case ('hello') {"],
          ['SwitchBlockCase', "@case ('hello') {Y case}", "@case ('hello') {"],
          ['Text', 'Y case'],
          ['SwitchBlockCaseGroup', '@case (42) {Z case}', '@case (42) {'],
          ['SwitchBlockCase', '@case (42) {Z case}', '@case (42) {'],
          ['Text', 'Z case'],
          ['SwitchBlockCaseGroup', '@default {No case matched}', '@default {'],
          ['SwitchBlockCase', '@default {No case matched}', '@default {'],
          ['Text', 'No case matched'],
        ]);
      });

      test('is correct for switch blocks with consecutive cases', () {
        const html = '@switch (cond.kind) {'
            "@case (x()) @case ('hello') {X case}"
            '@default {No case matched}'
            '}';
        expect(spansFromHtml(html), [
          ['SwitchBlock', html, '@switch (cond.kind) {', '}'],
          [
            'SwitchBlockCaseGroup',
            "@case (x()) @case ('hello') {X case}",
            "@case (x()) @case ('hello') {"
          ],
          ['SwitchBlockCase', '@case (x()) ', '@case (x()) '],
          ['SwitchBlockCase', "@case ('hello') {X case}", "@case ('hello') {"],
          ['Text', 'X case'],
          ['SwitchBlockCaseGroup', '@default {No case matched}', '@default {'],
          ['SwitchBlockCase', '@default {No case matched}', '@default {'],
          ['Text', 'No case matched'],
        ]);
      });

      test('is correct for switch blocks with exhaustive checking', () {
        const html = '@switch (cond.kind) {@case (x()) {X case}@default never;}';
        expect(spansFromHtml(html), [
          ['SwitchBlock', html, '@switch (cond.kind) {', '}'],
          ['SwitchBlockCaseGroup', '@case (x()) {X case}', '@case (x()) {'],
          ['SwitchBlockCase', '@case (x()) {X case}', '@case (x()) {'],
          ['Text', 'X case'],
          ['SwitchExhaustiveCheck', '@default never;', '@default never;'],
        ]);
      });
    });

    group('for loop blocks', () {
      test('is correct for loop blocks', () {
        const html =
            r'@for (item of items.foo.bar; track item.id; let i = $index, _o_d_d_ = $odd) {<h1>{{ item }}</h1>}'
            '@empty {There were no items in the list.}';
        expect(spansFromHtml(html), [
          [
            'ForLoopBlock',
            html,
            r'@for (item of items.foo.bar; track item.id; let i = $index, _o_d_d_ = $odd) {',
            '}',
          ],
          ['Variable', 'item', 'item', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', '', '', '<empty>'],
          ['Variable', r'i = $index', 'i', r'$index'],
          ['Variable', r'_o_d_d_ = $odd', '_o_d_d_', r'$odd'],
          ['Element', '<h1>{{ item }}</h1>', '<h1>', '</h1>'],
          ['BoundText', '{{ item }}'],
          ['ForLoopBlockEmpty', '@empty {There were no items in the list.}', '@empty {'],
          ['Text', 'There were no items in the list.'],
        ]);
      });
    });

    group('if blocks', () {
      test('is correct for if blocks', () {
        const html = '@if (cond.expr; as foo) {Main case was true!}'
            '@else if (other.expr) {Extra case was true!}'
            '@else {False case!}';
        expect(spansFromHtml(html), [
          ['IfBlock', html, '@if (cond.expr; as foo) {', '}'],
          [
            'IfBlockBranch',
            '@if (cond.expr; as foo) {Main case was true!}',
            '@if (cond.expr; as foo) {'
          ],
          ['Variable', 'foo', 'foo', '<empty>'],
          ['Text', 'Main case was true!'],
          [
            'IfBlockBranch',
            '@else if (other.expr) {Extra case was true!}',
            '@else if (other.expr) {'
          ],
          ['Text', 'Extra case was true!'],
          ['IfBlockBranch', '@else {False case!}', '@else {'],
          ['Text', 'False case!'],
        ]);
      });
    });

    group('@let declaration', () {
      test('is correct for a let declaration', () {
        expect(spansFromHtml('@let foo = 123;'), [
          ['LetDeclaration', '@let foo = 123;', 'foo', '123']
        ]);
      });
    });
  });

  group('expression absolute spans', () {
    String? spanOf(List<t.Node> nodes, String expr) {
      final found = findExpression(nodes, expr);
      if (found == null) return null;
      final source = (nodes.first.sourceSpan.start.file.content);
      return source.substring(found.sourceSpan.start, found.sourceSpan.end);
    }

    test('should provide absolute offsets of a bound property', () {
      final nodes = parseR3('<div [prop]="foo.bar"></div>').nodes;
      expect(spanOf(nodes, 'foo.bar'), 'foo.bar');
      expect(findExpression(nodes, 'foo.bar')!.sourceSpan.start, 13);
    });

    test('should provide absolute offsets of an event handler', () {
      final nodes = parseR3('<div (click)="foo.bar"></div>').nodes;
      expect(spanOf(nodes, 'foo.bar'), 'foo.bar');
    });

    test('should provide absolute offsets of an interpolation in text', () {
      final nodes = parseR3('<div>{{ foo }}</div>').nodes;
      final text = (nodes[0] as t.Element).children[0] as t.BoundText;
      final interpolation = (text.value as e.ASTWithSource).ast as e.Interpolation;
      final read = interpolation.expressions[0];
      expect(read.sourceSpan.start, 8);
      expect(read.sourceSpan.end, 11);
    });

    test('should provide absolute offsets of expressions in control flow blocks', () {
      const html = '@if (foo.bar) {} @for (item of items; track item.id) {}';
      final nodes = parseR3(html).nodes;
      final ifExpr = (nodes[0] as t.IfBlock).branches[0].expression! as e.ASTWithSource;
      expect(html.substring(ifExpr.ast.sourceSpan.start, ifExpr.ast.sourceSpan.end), 'foo.bar');
      final loop = nodes[1] as t.ForLoopBlock;
      expect(html.substring(loop.expression.ast.sourceSpan.start, loop.expression.ast.sourceSpan.end),
          'items');
      expect(html.substring(loop.trackBy!.ast.sourceSpan.start, loop.trackBy!.ast.sourceSpan.end),
          'item.id');
    });

    test('should provide absolute offsets of @let values', () {
      const html = '<div></div>@let total = a + b;';
      final decl = parseR3(html).nodes[1] as t.LetDeclaration;
      final value = decl.value as e.ASTWithSource;
      expect(html.substring(value.ast.sourceSpan.start, value.ast.sourceSpan.end), 'a + b');
    });
  });
}
