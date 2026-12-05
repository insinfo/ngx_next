// Ported from angular/packages/compiler/test/render3/view/binding_spec.ts

import 'package:ngx_next/src/compiler/directive_matching.dart';
import 'package:ngx_next/src/compiler/expression_parser/ast.dart' as e;
import 'package:ngx_next/src/compiler/render3/property_mapping.dart';
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as a;
import 'package:ngx_next/src/compiler/render3/t2_api.dart';
import 'package:ngx_next/src/compiler/render3/t2_binder.dart';
import 'package:ngx_next/src/compiler/render3/template.dart';
import 'package:test/test.dart';

import 'util.dart';

var _keyCounter = 0;

/// Test implementation of [DirectiveMeta] (TS: object literals + object spread).
class TestDirectiveMeta implements DirectiveMeta {
  TestDirectiveMeta({
    required this.name,
    required this.ref,
    required this.selector,
    required this.inputs,
    required this.outputs,
    this.exportAs,
    this.isComponent = false,
    this.isStructural = false,
    this.matchSource = MatchSource.Selector,
  });

  @override
  final String name;
  @override
  final DirectiveRef ref;
  @override
  final String? selector;
  @override
  final ClassPropertyMapping inputs;
  @override
  final ClassPropertyMapping outputs;
  @override
  final List<String>? exportAs;
  @override
  final bool isComponent;
  @override
  final bool isStructural;
  @override
  final MatchSource matchSource;
  @override
  List<String>? get ngContentSelectors => null;
  @override
  bool get preserveWhitespaces => false;
  @override
  LegacyAnimationTriggerNames? get animationTriggerNames => null;

  TestDirectiveMeta copyWith({
    ClassPropertyMapping? inputs,
    ClassPropertyMapping? outputs,
    MatchSource? matchSource,
  }) =>
      TestDirectiveMeta(
        name: name,
        ref: ref,
        selector: selector,
        inputs: inputs ?? this.inputs,
        outputs: outputs ?? this.outputs,
        exportAs: exportAs,
        isComponent: isComponent,
        isStructural: isStructural,
        matchSource: matchSource ?? this.matchSource,
      );

  @override
  DirectiveMeta withMergedBindings(
          ClassPropertyMapping inputs, ClassPropertyMapping outputs) =>
      copyWith(inputs: inputs, outputs: outputs);

  @override
  String toString() => '$name:${matchSource.name}';
}

TestDirectiveMeta makeDirectiveMeta({
  required String name,
  required String? selector,
  Map<String, String> inputs = const {},
  Map<String, String> outputs = const {},
  List<String>? exportAs,
  bool isComponent = false,
  bool isStructural = false,
  MatchSource matchSource = MatchSource.Selector,
}) {
  return TestDirectiveMeta(
    name: name,
    ref: DirectiveRef('$name#${_keyCounter++}'),
    selector: selector,
    inputs: ClassPropertyMapping.fromMappedObject(inputs),
    outputs: ClassPropertyMapping.fromMappedObject(outputs),
    exportAs: exportAs,
    isComponent: isComponent,
    isStructural: isStructural,
    matchSource: matchSource,
  );
}

SelectorMatcher<List<DirectiveMeta>> makeSelectorMatcher() {
  final matcher = SelectorMatcher<List<DirectiveMeta>>();
  matcher.addSelectables(CssSelector.parse('[ngFor][ngForOf]'), [
    makeDirectiveMeta(
      name: 'NgFor',
      inputs: {'ngForOf': 'ngForOf'},
      selector: '[ngFor][ngForOf]',
      isStructural: true,
    ),
  ]);
  matcher.addSelectables(CssSelector.parse('[dir]'), [
    makeDirectiveMeta(name: 'Dir', exportAs: ['dir'], selector: '[dir]'),
  ]);
  matcher.addSelectables(CssSelector.parse('[hasOutput]'), [
    makeDirectiveMeta(
      name: 'HasOutput',
      outputs: {'outputBinding': 'outputBinding'},
      selector: '[hasOutput]',
    ),
  ]);
  matcher.addSelectables(CssSelector.parse('[hasInput]'), [
    makeDirectiveMeta(
      name: 'HasInput',
      inputs: {'inputBinding': 'inputBinding'},
      selector: '[hasInput]',
    ),
  ]);
  matcher.addSelectables(CssSelector.parse('[sameSelectorAsInput]'), [
    makeDirectiveMeta(
      name: 'SameSelectorAsInput',
      inputs: {'sameSelectorAsInput': 'sameSelectorAsInput'},
      selector: '[sameSelectorAsInput]',
    ),
  ]);
  matcher.addSelectables(CssSelector.parse('comp'), [
    makeDirectiveMeta(name: 'Comp', isComponent: true, selector: 'comp'),
  ]);

  const simpleDirectives = ['a', 'b', 'c', 'd', 'e', 'f'];
  const deferBlockDirectives = ['loading', 'error', 'placeholder'];
  for (final dir in [...simpleDirectives, ...deferBlockDirectives]) {
    final name = dir[0].toUpperCase() + dir.substring(1).toLowerCase();
    matcher.addSelectables(CssSelector.parse('[$dir]'), [
      makeDirectiveMeta(name: 'Dir$name', isStructural: true, selector: '[$dir]'),
    ]);
  }

  return matcher;
}

BoundTarget<DirectiveMeta> bindTemplate(
  String template, {
  SelectorMatcher<List<DirectiveMeta>>? matcher,
  bool useDefaultMatcher = true,
}) {
  final parsed = parseTemplate(template, '');
  final binder = R3TargetBinder<DirectiveMeta>(
      matcher ?? (useDefaultMatcher ? makeSelectorMatcher() : null));
  return binder.bind(Target(template: parsed.nodes));
}

e.AST interpolationExpr(a.Node node, [int index = 0]) {
  final wrapper = (node as a.BoundText).value as e.ASTWithSource;
  return (wrapper.ast as e.Interpolation).expressions[index];
}

List<String> entityNames(Iterable<Object> entities) =>
    entities.map(templateEntityName).toList();

class _PipeCollector extends e.RecursiveAstVisitor {
  final List<e.BindingPipe> pipes = [];

  @override
  dynamic visitPipe(e.BindingPipe ast, dynamic context) {
    pipes.add(ast);
    return super.visitPipe(ast, context);
  }
}

class _BoundTextVisitor extends a.RecursiveVisitor {
  _BoundTextVisitor(this.astVisitor);
  final _PipeCollector astVisitor;

  @override
  void visitBoundText(a.BoundText text) {
    text.value.visit(astVisitor);
  }
}

a.Element? triggerOf(String template) {
  final parsed = parseTemplate(template, '');
  final bound = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
      .bind(Target(template: parsed.nodes));
  final block = bound.getDeferBlocks()[0];
  return bound.getDeferredTriggerTarget(block, block.triggers.viewport!);
}

void main() {
  group('findMatchingDirectivesAndPipes', () {
    test('should match directives and detect pipes in eager and deferrable parts of a template',
        () {
      const template = '''
      <div [title]="abc | uppercase"></div>
      @defer {
        <my-defer-cmp [label]="abc | lowercase" />
      } @placeholder {}
    ''';
      final result = findMatchingDirectivesAndPipes(
          template, ['[title]', 'my-defer-cmp', 'not-matching']);
      expect(result.regularDirectives, ['[title]']);
      expect(result.deferCandidateDirectives, ['my-defer-cmp']);
      expect(result.regularPipes, ['uppercase']);
      expect(result.deferCandidatePipes, ['lowercase']);
    });

    test('should return empty directive list if no selectors are provided', () {
      const template = '''
        <div [title]="abc | uppercase"></div>
        @defer {
          <my-defer-cmp [label]="abc | lowercase" />
        } @placeholder {}
      ''';
      final result = findMatchingDirectivesAndPipes(template, []);
      expect(result.regularDirectives, isEmpty);
      expect(result.deferCandidateDirectives, isEmpty);
      expect(result.regularPipes, ['uppercase']);
      expect(result.deferCandidatePipes, ['lowercase']);
    });

    test('should return a directive and a pipe only once (either as a regular or deferrable)',
        () {
      const template = '''
        <my-defer-cmp [label]="abc | lowercase" [title]="abc | uppercase" />
        @defer {
          <my-defer-cmp [label]="abc | lowercase" [title]="abc | uppercase" />
        } @placeholder {}
      ''';
      final result = findMatchingDirectivesAndPipes(
          template, ['[title]', 'my-defer-cmp', 'not-matching']);
      expect(result.regularDirectives, ['my-defer-cmp', '[title]']);
      expect(result.deferCandidateDirectives, isEmpty);
      expect(result.regularPipes, ['lowercase', 'uppercase']);
      expect(result.deferCandidatePipes, isEmpty);
    });

    test('should handle directives on elements with local refs', () {
      const template = '''
        <input [(ngModel)]="name" #ctrl="ngModel" required />
        @defer {
          <my-defer-cmp [label]="abc | lowercase" [title]="abc | uppercase" />
          <input [(ngModel)]="name" #ctrl="ngModel" required />
        } @placeholder {}
      ''';
      final result = findMatchingDirectivesAndPipes(template, [
        '[ngModel]:not([formControlName]):not([formControl])',
        '[title]',
        'my-defer-cmp',
        'not-matching',
      ]);
      expect(result.regularDirectives,
          ['[ngModel]:not([formControlName]):not([formControl])']);
      expect(result.deferCandidateDirectives, ['my-defer-cmp', '[title]']);
      expect(result.regularPipes, isEmpty);
      expect(result.deferCandidatePipes, ['lowercase', 'uppercase']);
    });
  });

  group('t2 binding', () {
    test('should bind a simple template', () {
      final template =
          parseTemplate('<div *ngFor="let item of items">{{item.name}}</div>', '');
      final binder = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>());
      final res = binder.bind(Target(template: template.nodes));

      final itemBinding = (findExpression(template.nodes, '{{item.name}}')! as e.Interpolation)
          .expressions[0] as e.PropertyRead;
      final item = itemBinding.receiver;
      final itemTarget = res.getExpressionTarget(item);
      expect(itemTarget, isA<a.Variable>());
      expect((itemTarget as a.Variable).value, r'$implicit');
      final itemTemplate = res.getDefinitionNodeOfSymbol(itemTarget);
      expect(itemTemplate, isNotNull);
      expect(res.getNestingLevel(itemTemplate!), 1);
    });

    test('should match directives when binding a simple template', () {
      final template =
          parseTemplate('<div *ngFor="let item of items">{{item.name}}</div>', '');
      final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
          .bind(Target(template: template.nodes));
      final directives = res.getDirectivesOfNode(template.nodes[0])!;
      expect(directives.length, 1);
      expect(directives[0].name, 'NgFor');
    });

    test('should match directives on namespaced elements', () {
      final template = parseTemplate('<svg><text dir>SVG</text></svg>', '');
      final matcher = SelectorMatcher<List<DirectiveMeta>>();
      matcher.addSelectables(CssSelector.parse('text[dir]'), [
        makeDirectiveMeta(name: 'Dir', selector: 'text[dir]'),
      ]);
      final res =
          R3TargetBinder<DirectiveMeta>(matcher).bind(Target(template: template.nodes));
      final svgNode = template.nodes[0] as a.Element;
      final directives = res.getDirectivesOfNode(svgNode.children[0])!;
      expect(directives.length, 1);
      expect(directives[0].name, 'Dir');
    });

    test('should match directives on ng-template nested in namespaced elements', () {
      final template =
          parseTemplate('<svg><ng-template [hasInput]="true"></ng-template></svg>', '');
      final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
          .bind(Target(template: template.nodes));
      final svgNode = template.nodes[0] as a.Element;
      final directives = res.getDirectivesOfNode(svgNode.children[0] as a.Template)!;
      expect(directives.length, 1);
      expect(directives[0].name, 'HasInput');
    });

    test('should not match directives intended for an element on a microsyntax template',
        () {
      final template = parseTemplate('<div *ngFor="let item of items" dir></div>', '');
      final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
          .bind(Target(template: template.nodes));
      final tmpl = template.nodes[0] as a.Template;
      final tmplDirectives = res.getDirectivesOfNode(tmpl)!;
      expect(tmplDirectives.map((d) => d.name).toList(), ['NgFor']);
      final elDirectives = res.getDirectivesOfNode(tmpl.children[0])!;
      expect(elDirectives.map((d) => d.name).toList(), ['Dir']);
    });

    test('should get @let declarations when resolving entities at the root', () {
      final res = bindTemplate('''
        @let one = 1;
        @let two = 2;
        @let sum = one + two;
      ''', useDefaultMatcher: false);
      expect(entityNames(res.getEntitiesInScope(null)), ['one', 'two', 'sum']);
    });

    test('should scope @let declarations to their current view', () {
      final template = parseTemplate('''
        @let one = 1;

        @if (true) {
          @let two = 2;
        }

        @if (true) {
          @let three = 3;
        }
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      expect(entityNames(res.getEntitiesInScope(null)), ['one']);
      expect(
          entityNames(
              res.getEntitiesInScope((template.nodes[1] as a.IfBlock).branches[0])),
          ['one', 'two']);
      expect(
          entityNames(
              res.getEntitiesInScope((template.nodes[2] as a.IfBlock).branches[0])),
          ['one', 'three']);
    });

    test('should resolve expressions to an @let declaration', () {
      final template = parseTemplate('''
        @let value = 1;
        {{value}}
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      final target = res.getExpressionTarget(interpolationExpr(template.nodes[1]));
      expect(target, isA<a.LetDeclaration>());
      expect((target as a.LetDeclaration).name, 'value');
    });

    test('should not resolve a `this` access to a template reference', () {
      final template = parseTemplate('''
        <input #value>
        {{this.value}}
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      expect(res.getExpressionTarget(interpolationExpr(template.nodes[1])), isNull);
    });

    test('should not resolve a `this` access to a template variable', () {
      final template = parseTemplate('<ng-template let-value>{{this.value}}</ng-template>', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      final templateNode = template.nodes[0] as a.Template;
      expect(res.getExpressionTarget(interpolationExpr(templateNode.children[0])), isNull);
    });

    test('should not resolve a `this` access to a `@let` declaration', () {
      final template = parseTemplate('''
        @let value = 1;
        {{this.value}}
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      expect(res.getExpressionTarget(interpolationExpr(template.nodes[1])), isNull);
    });

    test('should resolve reads of arrow function parameters to the parameter', () {
      final template = parseTemplate('''
        @let value = 1;
        @let other = 2;
        {{fn((value) => value + other)}}
        {{value}}
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      final call = interpolationExpr(template.nodes[2], 0) as e.Call;
      final outsideRead = interpolationExpr(template.nodes[2], 1);
      final arrowFn = call.args[0] as e.ArrowFunction;
      final param = arrowFn.parameters[0];
      final body = arrowFn.body as e.Binary;

      expect(res.getExpressionTarget(body.left), same(param));
      expect(res.getDefinitionNodeOfSymbol(param), same(arrowFn));
      expect(res.getExpressionTarget(body.right), isA<a.LetDeclaration>());
      expect(res.getExpressionTarget(outsideRead), isA<a.LetDeclaration>());

      final entities = res.getEntitiesInScope(arrowFn);
      expect(entities, contains(param));
      expect(entityNames(entities)..sort(), ['other', 'value']);
    });

    test('should resolve the definition node of let declarations', () {
      final template = parseTemplate('''
        @if (true) {
          @let one = 1;
        }

        @if (true) {
          @let two = 2;
        }
      ''', '');
      final res = R3TargetBinder<DirectiveMeta>(SelectorMatcher<List<DirectiveMeta>>())
          .bind(Target(template: template.nodes));
      final firstBranch = (template.nodes[0] as a.IfBlock).branches[0];
      final secondBranch = (template.nodes[1] as a.IfBlock).branches[0];
      expect(res.getDefinitionNodeOfSymbol(firstBranch.children[0]), same(firstBranch));
      expect(res.getDefinitionNodeOfSymbol(secondBranch.children[0]), same(secondBranch));
    });

    test('should resolve an element reference without a directive matcher', () {
      final template = parseTemplate('<div #foo></div>', '');
      final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
      final node = template.nodes[0] as a.Element;
      final result = res.getReferenceTarget(node.references[0]);
      expect(result, isA<a.Element>());
      expect((result as a.Element).name, 'div');
    });

    test('should throw for an empty target', () {
      expect(() => R3TargetBinder<DirectiveMeta>(null).bind(Target<DirectiveMeta>()),
          throwsA(isA<StateError>()));
    });

    group('scopes (ngx_next additions)', () {
      test('should resolve shadowed @for item variables to the innermost loop', () {
        final template = parseTemplate('''
          @for (item of items; track item) {
            @for (item of item.children; track item) {
              {{item}}
            }
          }
        ''', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final outer = template.nodes[0] as a.ForLoopBlock;
        final inner = outer.children[0] as a.ForLoopBlock;
        final target = res.getExpressionTarget(interpolationExpr(inner.children[0]));
        expect(target, same(inner.item));
        expect(res.getDefinitionNodeOfSymbol(inner.item), same(inner));
        expect(res.getNestingLevel(outer), 1);
        expect(res.getNestingLevel(inner), 2);
        // The `item.children` expression of the inner loop is read in the outer scope.
        final innerExpr = (inner.expression.ast as e.PropertyRead).receiver;
        expect(res.getExpressionTarget(innerExpr), same(outer.item));
      });

      test('should resolve @for implicit and aliased context variables', () {
        final template = parseTemplate(r'''
          @for (item of items; track $index; let i = $index) {
            {{$index}} {{i}} {{$count}}
          }
        ''', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final loop = template.nodes[0] as a.ForLoopBlock;
        final text = loop.children[0];
        final index = res.getExpressionTarget(interpolationExpr(text, 0)) as a.Variable;
        final alias = res.getExpressionTarget(interpolationExpr(text, 1)) as a.Variable;
        final count = res.getExpressionTarget(interpolationExpr(text, 2)) as a.Variable;
        expect(index.name, r'$index');
        expect(alias.name, 'i');
        expect(alias.value, r'$index');
        expect(count.value, r'$count');
        // The track expression is evaluated in the scope of the loop.
        final track = (loop.trackBy!.ast as e.PropertyRead);
        expect(res.getExpressionTarget(track), same(index));
      });

      test('should resolve @if aliases only inside their branch', () {
        final template = parseTemplate('''
          @if (user; as u) {{{u}}} @else {{{u}}}
        ''', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final block = template.nodes[0] as a.IfBlock;
        final mainTarget =
            res.getExpressionTarget(interpolationExpr(block.branches[0].children[0]));
        expect(mainTarget, same(block.branches[0].expressionAlias));
        expect(res.getExpressionTarget(interpolationExpr(block.branches[1].children[0])),
            isNull);
      });

      test('should make references visible to the whole template and nested views', () {
        final template = parseTemplate('''
          @if (cond) { {{ref.value}} }
          <input #ref>
        ''', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final block = template.nodes[0] as a.IfBlock;
        final read = (interpolationExpr(block.branches[0].children[0]) as e.PropertyRead)
            .receiver;
        final input = template.nodes[1] as a.Element;
        expect(res.getExpressionTarget(read), same(input.references[0]));
      });

      test('should resolve references exported via exportAs to the directive', () {
        final template = parseTemplate('<div dir #d="dir"></div><comp #c></comp>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final div = template.nodes[0] as a.Element;
        final comp = template.nodes[1] as a.Element;
        final dirTarget = res.getReferenceTarget(div.references[0]);
        expect(dirTarget, isA<DirectiveReferenceTarget<DirectiveMeta>>());
        final typed = dirTarget as DirectiveReferenceTarget<DirectiveMeta>;
        expect(typed.directive.name, 'Dir');
        expect(typed.node, same(div));
        final compTarget =
            res.getReferenceTarget(comp.references[0]) as DirectiveReferenceTarget<DirectiveMeta>;
        expect(compTarget.directive.name, 'Comp');
      });

      test('should leave references to unknown exportAs names unmapped', () {
        final template = parseTemplate('<div dir #d="unknown"></div>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final div = template.nodes[0] as a.Element;
        expect(res.getReferenceTarget(div.references[0]), isNull);
      });

      test('should register ng-template references in the outer scope', () {
        final template = parseTemplate('<ng-template #tpl let-x>{{x}}</ng-template>{{tpl}}', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final tpl = template.nodes[0] as a.Template;
        expect(res.getExpressionTarget(interpolationExpr(template.nodes[1])),
            same(tpl.references[0]));
        expect(res.getExpressionTarget(interpolationExpr(tpl.children[0])),
            same(tpl.variables[0]));
        expect(entityNames(res.getEntitiesInScope(tpl)), ['tpl', 'x']);
      });

      test('should expose @switch case scopes', () {
        final template = parseTemplate('''
          @switch (mode) { @case ('a') { @let x = 1; {{x}} } @default { {{x}} } }
        ''', '');
        final res = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final block = template.nodes[0] as a.SwitchBlock;
        final first = block.groups[0];
        final second = block.groups[1];
        expect(res.getExpressionTarget(interpolationExpr(first.children[1])),
            same(first.children[0]));
        expect(res.getExpressionTarget(interpolationExpr(second.children[0])), isNull);
      });
    });

    group('matching inputs to consuming directives', () {
      test('should work for bound attributes', () {
        final template = parseTemplate('<div hasInput [inputBinding]="myValue"></div>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Element;
        final consumer = res.getConsumerOfBinding(el.inputs[0]) as DirectiveMeta;
        expect(consumer.name, 'HasInput');
      });

      test('should work for text attributes on elements', () {
        final template = parseTemplate('<div hasInput inputBinding="text"></div>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Element;
        final consumer = res.getConsumerOfBinding(el.attributes[1]) as DirectiveMeta;
        expect(consumer.name, 'HasInput');
      });

      test('should work for text attributes on templates', () {
        final template =
            parseTemplate('<ng-template hasInput inputBinding="text"></ng-template>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Template;
        final consumer = res.getConsumerOfBinding(el.attributes[1]) as DirectiveMeta;
        expect(consumer.name, 'HasInput');
      });

      test('should not match directives on attribute bindings with the same name as an input',
          () {
        final template =
            parseTemplate('<ng-template [attr.sameSelectorAsInput]="123"></ng-template>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Template;
        expect(res.getConsumerOfBinding(el.inputs[0]), same(el));
      });

      test('should bind to the encompassing node when no directive input is matched', () {
        final template = parseTemplate('<span dir></span>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Element;
        expect(res.getConsumerOfBinding(el.attributes[0]), same(el));
      });
    });

    group('matching outputs to consuming directives', () {
      test('should work for bound events', () {
        final template =
            parseTemplate(r'<div hasOutput (outputBinding)="myHandler($event)"></div>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Element;
        final consumer = res.getConsumerOfBinding(el.outputs[0]) as DirectiveMeta;
        expect(consumer.name, 'HasOutput');
      });

      test('should bind to the encompassing node when no directive output is matched', () {
        final template =
            parseTemplate(r'<span dir (fakeOutput)="myHandler($event)"></span>', '');
        final res = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final el = template.nodes[0] as a.Element;
        expect(res.getConsumerOfBinding(el.outputs[0]), same(el));
      });
    });

    group('extracting defer blocks info', () {
      test('should extract top-level defer blocks', () {
        final bound = bindTemplate('''
            @defer {<cmp-a />}
            @defer {<cmp-b />}
            <cmp-c />
          ''');
        expect(bound.getDeferBlocks().length, 2);
      });

      test('should extract nested defer blocks and associated pipes', () {
        final bound = bindTemplate('''
            @defer {
              {{ name | pipeA }}
              @defer {
                {{ name | pipeB }}
              }
            } @loading {
              @defer {
                {{ name | pipeC }}
              }
              {{ name | loading }}
            } @placeholder {
              @defer {
                {{ name | pipeD }}
              }
              {{ name | placeholder }}
            } @error {
              @defer {
                {{ name | pipeE }}
              }
              {{ name | error }}
            }
            {{ name | pipeF }}
          ''');
        expect(bound.getDeferBlocks().length, 5);
        expect(bound.getEagerlyUsedPipes(), ['placeholder', 'loading', 'error', 'pipeF']);
        expect(bound.getUsedPipes(), [
          'pipeA',
          'pipeB',
          'pipeD',
          'placeholder',
          'pipeC',
          'loading',
          'pipeE',
          'error',
          'pipeF',
        ]);
      });

      test('should identify pipes used after a nested defer block as being lazy', () {
        final bound = bindTemplate('''
          @defer {
            {{ name | pipeA }}
            @defer {
              {{ name | pipeB }}
            }
            {{ name | pipeC }}
          }
          ''');
        expect(bound.getUsedPipes(), ['pipeA', 'pipeB', 'pipeC']);
        expect(bound.getEagerlyUsedPipes(), isEmpty);
      });

      test('should extract nested defer blocks and associated directives', () {
        final bound = bindTemplate('''
            @defer {
              <img *a />
              @defer {
                <img *b />
              }
            } @loading {
              @defer {
                <img *c />
              }
              <img *loading />
            } @placeholder {
              @defer {
                <img *d />
              }
              <img *placeholder />
            } @error {
              @defer {
                <img *e />
              }
              <img *error />
            }
            <img *f />
          ''');
        expect(bound.getDeferBlocks().length, 5);
        expect(bound.getEagerlyUsedDirectives().map((d) => d.name).toList(),
            ['DirPlaceholder', 'DirLoading', 'DirError', 'DirF']);
        expect(bound.getUsedDirectives().map((d) => d.name).toList(), [
          'DirA',
          'DirB',
          'DirD',
          'DirPlaceholder',
          'DirC',
          'DirLoading',
          'DirE',
          'DirError',
          'DirF',
        ]);
      });

      test('should identify directives used after a nested defer block as being lazy', () {
        final bound = bindTemplate('''
          @defer {
            <img *a />
            @defer {<img *b />}
            <img *c />
          }
          ''');
        expect(bound.getUsedDirectives().map((d) => d.name).toList(), ['DirA', 'DirB', 'DirC']);
        expect(bound.getEagerlyUsedDirectives(), isEmpty);
      });

      test('should track enclosing defer blocks for pipes', () {
        final template = parseTemplate('''
          {{ 'outside' | pipeA }}
          @defer (name blockA) {
            {{ 'in A' | pipeB }}
            @defer (name blockB) {
              {{ 'in B' | pipeC }}
            }
          }
        ''', '');
        final bound = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final deferBlocks = bound.getDeferBlocks();
        expect(deferBlocks.length, 2);

        final collector = _PipeCollector();
        a.r3VisitAll(_BoundTextVisitor(collector), template.nodes);
        e.BindingPipe pipe(String name) => collector.pipes.firstWhere((p) => p.name == name);

        expect(bound.getDeferBlocksOfPipe(pipe('pipeA')), isEmpty);
        expect(bound.getDeferBlocksOfPipe(pipe('pipeB')), [deferBlocks[0]]);
        expect(bound.getDeferBlocksOfPipe(pipe('pipeC')), [deferBlocks[0], deferBlocks[1]]);
      });

      test('should track enclosing defer blocks for element and template nodes', () {
        final template = parseTemplate('''
          <div id="outside"></div>
          @defer (name blockA) {
            <div id="insideA"></div>
            <div *a id="templateInsideA"></div>
            @defer (name blockB) {
              <div id="insideB"></div>
            }
          }
        ''', '');
        final bound = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final deferBlocks = bound.getDeferBlocks();
        expect(deferBlocks.length, 2);

        final divOutside = template.nodes[0];
        final blockA = template.nodes[1] as a.DeferredBlock;
        final divInsideA = blockA.children[0];
        final templateInsideA = blockA.children[1];
        final blockB = blockA.children[2] as a.DeferredBlock;
        final divInsideB = blockB.children[0];

        expect(bound.getDeferBlocksOfNode(divOutside), isEmpty);
        expect(bound.isDeferred(divOutside), isFalse);
        expect(bound.getDeferBlocksOfNode(divInsideA), [deferBlocks[0]]);
        expect(bound.getDeferBlocksOfNode(templateInsideA), [deferBlocks[0]]);
        expect(bound.getDeferBlocksOfNode(divInsideB), [deferBlocks[0], deferBlocks[1]]);
        expect(bound.isDeferred(divInsideB), isTrue);
      });

      test('should identify a trigger element that is a parent of the deferred block', () {
        expect(triggerOf('''
          <div #trigger>
            @defer (on viewport(trigger)) {}
          </div>
          ''')?.name, 'div');
      });

      test('should identify a trigger element outside of the deferred block', () {
        expect(triggerOf('''
            <div>
              @defer (on viewport(trigger)) {}
            </div>

            <div>
              <div>
                <button #trigger></button>
              </div>
            </div>
          ''')?.name, 'button');
      });

      test('should identify a trigger element in a parent embedded view', () {
        expect(triggerOf('''
            <div *ngFor="let item of items">
              <button #trigger></button>

              <div *ngFor="let child of item.children">
                <div *ngFor="let grandchild of child.children">
                  @defer (on viewport(trigger)) {}
                </div>
              </div>
            </div>
          ''')?.name, 'button');
      });

      test('should identify a trigger element inside the placeholder', () {
        expect(triggerOf('''
            @defer (on viewport(trigger)) {
              main
            } @placeholder {
              <button #trigger></button>
            }
          ''')?.name, 'button');
      });

      test('should not identify a trigger inside the main content block', () {
        expect(triggerOf('@defer (on viewport(trigger)) {<button #trigger></button>}'), isNull);
      });

      test('should identify a trigger element on a component', () {
        expect(triggerOf('''
            @defer (on viewport(trigger)) {}

            <comp #trigger/>
          ''')?.name, 'comp');
      });

      test('should identify a trigger element on a directive', () {
        expect(triggerOf('''
            @defer (on viewport(trigger)) {}

            <button dir #trigger="dir"></button>
          ''')?.name, 'button');
      });

      test('should identify an implicit trigger inside the placeholder block', () {
        expect(triggerOf('''
          <div #trigger>
            @defer (on viewport) {} @placeholder {<button></button>}
          </div>
          ''')?.name, 'button');
      });

      test('should identify an implicit trigger inside the placeholder block with comments',
          () {
        // Comments are not collected by default; enable collection to exercise the safeguard.
        final template = parseTemplate('''
            @defer (on viewport) {
              main
            } @placeholder {
              <!-- before -->
              <button #trigger></button>
              <!-- after -->
            }
          ''', '', const ParseTemplateOptions(collectCommentNodes: true));
        final bound = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher())
            .bind(Target(template: template.nodes));
        final block = bound.getDeferBlocks()[0];
        expect(bound.getDeferredTriggerTarget(block, block.triggers.viewport!)?.name, 'button');
      });

      test('should not identify an implicit trigger if the placeholder has multiple root nodes',
          () {
        expect(triggerOf('''
            <div #trigger>
              @defer (on viewport) {} @placeholder {<button></button><div></div>}
            </div>
            '''), isNull);
      });

      test('should not identify an implicit trigger if there is no placeholder', () {
        expect(triggerOf('''
          <div #trigger>
            @defer (on viewport) {}
            <button></button>
          </div>
          '''), isNull);
      });

      test('should not identify an implicit trigger if the placeholder has a single root text node',
          () {
        expect(triggerOf('''
              <div #trigger>
                @defer (on viewport) {} @placeholder {hello}
              </div>
              '''), isNull);
      });

      test('should not identify a trigger inside a sibling embedded view', () {
        expect(triggerOf('''
            <div *ngIf="cond">
              <button #trigger></button>
            </div>

            @defer (on viewport(trigger)) {}
          '''), isNull);
      });

      test('should not identify a trigger element in an embedded view inside the placeholder',
          () {
        expect(triggerOf('''
            @defer (on viewport(trigger)) {
              main
            } @placeholder {
              <div *ngIf="cond"><button #trigger></button></div>
            }
          '''), isNull);
      });

      test('should not identify a trigger element inside the a deferred block within the placeholder',
          () {
        expect(triggerOf('''
                @defer (on viewport(trigger)) {
                  main
                } @placeholder {
                  @defer {
                    <button #trigger></button>
                  }
                }
              '''), isNull);
      });

      test('should not identify a trigger element on a template', () {
        expect(triggerOf('''
            @defer (on viewport(trigger)) {}

            <ng-template #trigger></ng-template>
          '''), isNull);
      });

      test('should resolve hover and interaction triggers', () {
        final template = parseTemplate(
            '<span #s></span>@defer (on hover(s); prefetch on interaction(s)) {}', '');
        final bound = R3TargetBinder<DirectiveMeta>(null).bind(Target(template: template.nodes));
        final block = bound.getDeferBlocks()[0];
        expect(bound.getDeferredTriggerTarget(block, block.triggers.hover!)?.name, 'span');
        expect(bound.getDeferredTriggerTarget(block, block.prefetchTriggers.interaction!)?.name,
            'span');
        expect(bound.getDeferredTriggerTarget(block, block.triggers.hover!),
            same(template.nodes[0]));
      });
    });

    group('used pipes', () {
      test('should record pipes used in interpolations', () {
        expect(bindTemplate('{{value|date}}').getUsedPipes(), ['date']);
      });

      test('should record pipes used in bound attributes', () {
        expect(bindTemplate('<person [age]="age|number"></person>').getUsedPipes(), ['number']);
      });

      test('should record pipes used in bound template attributes', () {
        expect(bindTemplate('<ng-template [ngIf]="obs|async"></ng-template>').getUsedPipes(),
            ['async']);
      });

      test('should record pipes used in control flow and @let', () {
        expect(
            bindTemplate('@let x = a | p1; @if (b | p2) {} @for (i of c | p3; track i) {}')
                .getUsedPipes(),
            ['p1', 'p2', 'p3']);
      });

      // TODO(i18n): 'should record pipes used in ICUs' requires the I18nMetaVisitor (ICUs are only
      // converted to `t.Icu` nodes when they carry i18n metadata).
    });

    group('directive de-duplication', () {
      List<String> formatMatches(List<DirectiveMeta> matches) =>
          matches.map((dir) => '${dir.name}:${dir.matchSource.name}').toList();

      test('should give precedence to the template-matched directive over a host-directive-based match',
          () {
        final matcher = SelectorMatcher<List<DirectiveMeta>>();
        final hostDir = makeDirectiveMeta(
            name: 'HostDir', selector: '[dir]', matchSource: MatchSource.HostDirective);
        matcher.addSelectables(
            CssSelector.parse('[dir]'), [hostDir.copyWith(matchSource: MatchSource.Selector)]);
        matcher.addSelectables(CssSelector.parse('[dir]'), [
          makeDirectiveMeta(name: 'Dir', selector: '[dir]'),
          hostDir,
        ]);

        final template = parseTemplate('<div dir></div>', '');
        final res =
            R3TargetBinder<DirectiveMeta>(matcher).bind(Target(template: template.nodes));
        expect(formatMatches(res.getDirectivesOfNode(template.nodes[0])!),
            ['HostDir:Selector', 'Dir:Selector']);
      });

      test('should de-duplicate directives that match multiple times as host directives', () {
        final matcher = SelectorMatcher<List<DirectiveMeta>>();
        final hostDir = makeDirectiveMeta(
            name: 'HostDir', selector: null, matchSource: MatchSource.HostDirective);
        final oneDir = makeDirectiveMeta(name: 'OneDir', selector: '[dir]');
        final twoDir = makeDirectiveMeta(name: 'TwoDir', selector: '[dir]');
        matcher.addSelectables(CssSelector.parse('[dir]'), [oneDir, hostDir]);
        matcher.addSelectables(CssSelector.parse('[dir]'), [twoDir, hostDir]);

        final template = parseTemplate('<div dir></div>', '');
        final res =
            R3TargetBinder<DirectiveMeta>(matcher).bind(Target(template: template.nodes));
        expect(formatMatches(res.getDirectivesOfNode(template.nodes[0])!),
            ['OneDir:Selector', 'HostDir:HostDirective', 'TwoDir:Selector']);
      });

      ({DirectiveMeta mergedHost, BoundTarget<DirectiveMeta> res, a.Node element}) mergeCase(
          {required bool outputs, required String firstAlias, required String secondKey,
          required String secondAlias}) {
        final matcher = SelectorMatcher<List<DirectiveMeta>>();
        final hostDir = makeDirectiveMeta(
            name: 'HostDir', selector: null, matchSource: MatchSource.HostDirective);
        final oneDir = makeDirectiveMeta(name: 'OneDir', selector: '[dir]');
        final twoDir = makeDirectiveMeta(name: 'TwoDir', selector: '[dir]');
        TestDirectiveMeta withMapping(Map<String, String> mapping) => outputs
            ? hostDir.copyWith(outputs: ClassPropertyMapping.fromMappedObject(mapping))
            : hostDir.copyWith(inputs: ClassPropertyMapping.fromMappedObject(mapping));
        matcher.addSelectables(
            CssSelector.parse('[dir]'), [oneDir, withMapping({'one': firstAlias})]);
        matcher.addSelectables(
            CssSelector.parse('[dir]'), [twoDir, withMapping({secondKey: secondAlias})]);

        final template = parseTemplate('<div dir></div>', '');
        final res =
            R3TargetBinder<DirectiveMeta>(matcher).bind(Target(template: template.nodes));
        final element = template.nodes[0];
        final mergedHost =
            res.getDirectivesOfNode(element)!.firstWhere((d) => d.name == 'HostDir');
        return (mergedHost: mergedHost, res: res, element: element);
      }

      test('should merge the `inputs` of duplicated host directives', () {
        final r = mergeCase(
            outputs: false, firstAlias: 'one', secondKey: 'two', secondAlias: 'twoAlias');
        expect(r.mergedHost.matchSource, MatchSource.HostDirective);
        expect(r.mergedHost.inputs.toDirectMappedObject(), {'one': 'one', 'two': 'twoAlias'});
        expect(r.res.getConflictingHostDirectiveBindings(r.element), isNull);
      });

      test('should merge the `outputs` of duplicated host directives', () {
        final r = mergeCase(
            outputs: true, firstAlias: 'one', secondKey: 'two', secondAlias: 'twoAlias');
        expect(r.mergedHost.matchSource, MatchSource.HostDirective);
        expect(r.mergedHost.outputs.toDirectMappedObject(), {'one': 'one', 'two': 'twoAlias'});
        expect(r.res.getConflictingHostDirectiveBindings(r.element), isNull);
      });

      test('should capture conflicting input bindings in host directives', () {
        final r = mergeCase(
            outputs: false, firstAlias: 'one', secondKey: 'one', secondAlias: 'oneAlias');
        final conflict = r.res.getConflictingHostDirectiveBindings(r.element)![0];
        expect(r.mergedHost.inputs.toDirectMappedObject(), {'one': 'one'});
        expect(conflict.kind, 'input');
        expect(conflict.classPropertyName, 'one');
        expect(conflict.conflictingAliases.toList(), ['one', 'oneAlias']);
      });

      test('should not capture conflicting input bindings if they are equivalent', () {
        final r = mergeCase(
            outputs: false, firstAlias: 'oneAlias', secondKey: 'one', secondAlias: 'oneAlias');
        expect(r.mergedHost.inputs.toDirectMappedObject(), {'one': 'oneAlias'});
        expect(r.res.getConflictingHostDirectiveBindings(r.element), isNull);
      });

      test('should capture conflicting output bindings in host directives', () {
        final r = mergeCase(
            outputs: true, firstAlias: 'one', secondKey: 'one', secondAlias: 'oneAlias');
        final conflict = r.res.getConflictingHostDirectiveBindings(r.element)![0];
        expect(r.mergedHost.outputs.toDirectMappedObject(), {'one': 'one'});
        expect(conflict.kind, 'output');
        expect(conflict.classPropertyName, 'one');
        expect(conflict.conflictingAliases.toList(), ['one', 'oneAlias']);
      });

      test('should not capture conflicting output bindings if they are equivalent', () {
        final r = mergeCase(
            outputs: true, firstAlias: 'oneAlias', secondKey: 'one', secondAlias: 'oneAlias');
        expect(r.mergedHost.outputs.toDirectMappedObject(), {'one': 'oneAlias'});
        expect(r.res.getConflictingHostDirectiveBindings(r.element), isNull);
      });

      test('should match foreign components by tag name', () {
        final template = parseTemplate('<FancyButton></FancyButton>', '');
        final foreignMatcher = SelectorlessMatcher<ForeignComponentMeta>({
          'FancyButton': [ForeignComponentMeta('FancyButton')],
        });
        final res = R3TargetBinder<DirectiveMeta>(
                SelectorMatcher<List<DirectiveMeta>>(), foreignMatcher)
            .bind(Target(template: template.nodes));
        final foreignComp = res.getForeignComponent(template.nodes[0] as a.Element);
        expect(foreignComp, isNotNull);
        expect(foreignComp!.name, 'FancyButton');
      });

      test('should throw an error when tag matches both directive and foreign component', () {
        final template = parseTemplate('<comp></comp>', '');
        final foreignMatcher = SelectorlessMatcher<ForeignComponentMeta>({
          'comp': [ForeignComponentMeta('comp')],
        });
        final binder = R3TargetBinder<DirectiveMeta>(makeSelectorMatcher(), foreignMatcher);
        expect(
            () => binder.bind(Target(template: template.nodes)),
            throwsA(isA<StateError>().having((e) => e.message, 'message',
                "Conflict: Element 'comp' matches both an Angular directive and a foreign component.")));
      });
    });
  });
}
