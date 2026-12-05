// Ported from angular/packages/compiler/test/render3/r3_template_transform_spec.ts
// (deferred blocks, switch/for/if blocks, @let, @content and ng-container sections).

import 'package:ngx_next/src/compiler/expression_parser/ast.dart'
    show BindingType;
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as t;
import 'package:test/test.dart';

import 'util.dart';

Matcher throwsMsg(Pattern pattern) =>
    throwsA(predicate((Object? e) => pattern.allMatches('$e').isNotEmpty,
        'error matching $pattern'));

void expectError(String template, Pattern pattern) {
  expect(() => parseR3(template), throwsMsg(pattern));
}

const _forImplicitVars = [
  ['Variable', r'$index', r'$index'],
  ['Variable', r'$first', r'$first'],
  ['Variable', r'$last', r'$last'],
  ['Variable', r'$even', r'$even'],
  ['Variable', r'$odd', r'$odd'],
  ['Variable', r'$count', r'$count'],
];

void main() {
  group('deferred blocks', () {
    test('should parse a simple deferred block', () {
      expect(humanizeHtml('@defer{hello}'), [
        ['DeferredBlock'],
        ['Text', 'hello']
      ]);
    });

    test('should parse a deferred block with a `when` trigger', () {
      expect(humanizeHtml('@defer (when isVisible() && loaded){hello}'), [
        ['DeferredBlock'],
        ['BoundDeferredTrigger', 'isVisible() && loaded'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with a single `on` trigger', () {
      expect(humanizeHtml('@defer (on idle){hello}'), [
        ['DeferredBlock'],
        ['IdleDeferredTrigger'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with multiple `on` triggers', () {
      expect(humanizeHtml('@defer (on idle, viewport(button)){hello}'), [
        ['DeferredBlock'],
        ['IdleDeferredTrigger'],
        ['ViewportDeferredTrigger', 'button'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with a non-parenthesized trigger at the end',
        () {
      expect(
          humanizeHtml('@defer (on idle, viewport(button), immediate){hello}'), [
        ['DeferredBlock'],
        ['IdleDeferredTrigger'],
        ['ViewportDeferredTrigger', 'button'],
        ['ImmediateDeferredTrigger'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with `when` and `on` triggers', () {
      expect(
          humanizeHtml(
              '@defer (when isVisible(); on timer(100ms), idle, viewport(button)){hello}'),
          [
            ['DeferredBlock'],
            ['BoundDeferredTrigger', 'isVisible()'],
            ['TimerDeferredTrigger', 100],
            ['IdleDeferredTrigger'],
            ['ViewportDeferredTrigger', 'button'],
            ['Text', 'hello'],
          ]);
    });

    test('should allow new line after trigger name', () {
      expect(
          humanizeHtml(
              '@defer(\nwhen\nisVisible(); on\ntimer(100ms),\nidle, viewport(button)){hello}'),
          [
            ['DeferredBlock'],
            ['BoundDeferredTrigger', 'isVisible()'],
            ['TimerDeferredTrigger', 100],
            ['IdleDeferredTrigger'],
            ['ViewportDeferredTrigger', 'button'],
            ['Text', 'hello'],
          ]);
    });

    test('should parse a deferred block with a timer set in seconds', () {
      expect(humanizeHtml('@defer (on timer(10s)){hello}'), [
        ['DeferredBlock'],
        ['TimerDeferredTrigger', 10000],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with a timer with a decimal point', () {
      expect(humanizeHtml('@defer (on timer(1.5s)){hello}'), [
        ['DeferredBlock'],
        ['TimerDeferredTrigger', 1500],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with a timer that has no units', () {
      expect(humanizeHtml('@defer (on timer(100)){hello}'), [
        ['DeferredBlock'],
        ['TimerDeferredTrigger', 100],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with a hover trigger', () {
      expect(humanizeHtml('@defer (on hover(button)){hello}'), [
        ['DeferredBlock'],
        ['HoverDeferredTrigger', 'button'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with an interaction trigger', () {
      expect(humanizeHtml('@defer (on interaction(button)){hello}'), [
        ['DeferredBlock'],
        ['InteractionDeferredTrigger', 'button'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with connected blocks', () {
      expect(
          humanizeHtml('@defer {<calendar-cmp [date]="current"/>}'
              '@loading {Loading...}'
              '@placeholder {Placeholder content!}'
              '@error {Loading failed :(}'),
          [
            ['DeferredBlock'],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['BoundAttribute', BindingType.Property, 'date', 'current'],
            ['DeferredBlockPlaceholder'],
            ['Text', 'Placeholder content!'],
            ['DeferredBlockLoading'],
            ['Text', 'Loading...'],
            ['DeferredBlockError'],
            ['Text', 'Loading failed :('],
          ]);
    });

    test('should parse a deferred block with comments between the connected blocks',
        () {
      expect(
          humanizeHtml('@defer {<calendar-cmp [date]="current"/>}'
              '<!-- Show this while loading --> @loading {Loading...}'
              '<!-- Show this on the server --> @placeholder {Placeholder content!}'
              '<!-- Show this on error --> @error {Loading failed :(}'),
          [
            ['DeferredBlock'],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['BoundAttribute', BindingType.Property, 'date', 'current'],
            ['DeferredBlockPlaceholder'],
            ['Text', 'Placeholder content!'],
            ['DeferredBlockLoading'],
            ['Text', 'Loading...'],
            ['DeferredBlockError'],
            ['Text', 'Loading failed :('],
          ]);
    });

    test(
        'should parse a deferred block with connected blocks that have an arbitrary '
        'amount of whitespace between them when preserveWhitespaces is enabled', () {
      const template = '@defer {<calendar-cmp [date]="current"/>}'
          '           @loading {Loading...}       '
          '\n\n @placeholder {Placeholder content!} \n\n'
          '@error {Loading failed :(}';
      expect(humanize(parseR3(template, preserveWhitespaces: true).nodes), [
        ['DeferredBlock'],
        ['Element', 'calendar-cmp', '#selfClosing'],
        ['BoundAttribute', BindingType.Property, 'date', 'current'],
        ['DeferredBlockPlaceholder'],
        ['Text', 'Placeholder content!'],
        ['DeferredBlockLoading'],
        ['Text', 'Loading...'],
        ['DeferredBlockError'],
        ['Text', 'Loading failed :('],
      ]);
    });

    test('should parse a loading block with parameters', () {
      expect(
          humanizeHtml('@defer{<calendar-cmp [date]="current"/>}'
              '@loading (after 100ms; minimum 1.5s){Loading...}'),
          [
            ['DeferredBlock'],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['BoundAttribute', BindingType.Property, 'date', 'current'],
            ['DeferredBlockLoading', 'after 100ms', 'minimum 1500ms'],
            ['Text', 'Loading...'],
          ]);
    });

    test('should parse a placeholder block with parameters', () {
      expect(
          humanizeHtml('@defer {<calendar-cmp [date]="current"/>}'
              '@placeholder (minimum 1.5s){Placeholder...}'),
          [
            ['DeferredBlock'],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['BoundAttribute', BindingType.Property, 'date', 'current'],
            ['DeferredBlockPlaceholder', 'minimum 1500ms'],
            ['Text', 'Placeholder...'],
          ]);
    });

    test('should parse a deferred block with prefetch triggers', () {
      expect(
          humanizeHtml(
              '@defer (on idle; prefetch on viewport(button), hover(button); prefetch when shouldPrefetch()){hello}'),
          [
            ['DeferredBlock'],
            ['IdleDeferredTrigger'],
            ['ViewportDeferredTrigger', 'button'],
            ['HoverDeferredTrigger', 'button'],
            ['BoundDeferredTrigger', 'shouldPrefetch()'],
            ['Text', 'hello'],
          ]);
    });

    test('should parse prefetch `on idle(100)` trigger and preserve timeout', () {
      expect(humanizeHtml('@defer (on idle; prefetch on idle(100)){hello}'), [
        ['DeferredBlock'],
        ['IdleDeferredTrigger'],
        ['IdleDeferredTrigger', 100],
        ['Text', 'hello'],
      ]);
    });

    test('should parse hydrate `on idle(100)` trigger and preserve timeout', () {
      expect(humanizeHtml('@defer (on idle; hydrate on idle(100)){hello}'), [
        ['DeferredBlock'],
        ['IdleDeferredTrigger', 100],
        ['IdleDeferredTrigger'],
        ['Text', 'hello'],
      ]);
    });

    test('should allow arbitrary number of spaces after the `prefetch` keyword', () {
      expect(
          humanizeHtml(
              '@defer (on idle; prefetch         on viewport(button), hover(button); prefetch    when shouldPrefetch()){hello}'),
          [
            ['DeferredBlock'],
            ['IdleDeferredTrigger'],
            ['ViewportDeferredTrigger', 'button'],
            ['HoverDeferredTrigger', 'button'],
            ['BoundDeferredTrigger', 'shouldPrefetch()'],
            ['Text', 'hello'],
          ]);
    });

    test('should parse the hydrate-specific `never` trigger', () {
      expect(humanizeHtml('@defer (on idle; hydrate never){hello}'), [
        ['DeferredBlock'],
        ['NeverDeferredTrigger'],
        ['IdleDeferredTrigger'],
        ['Text', 'hello'],
      ]);
    });

    test('should parse a deferred block with hydrate triggers', () {
      expect(
          humanizeHtml(
              '@defer (on idle; hydrate on viewport, hover, timer(500); hydrate when shouldHydrate()){hello}'),
          [
            ['DeferredBlock'],
            ['ViewportDeferredTrigger', null],
            ['HoverDeferredTrigger', null],
            ['TimerDeferredTrigger', 500],
            ['BoundDeferredTrigger', 'shouldHydrate()'],
            ['IdleDeferredTrigger'],
            ['Text', 'hello'],
          ]);
    });

    test('should allow arbitrary number of spaces after the `hydrate` keyword', () {
      expect(
          humanizeHtml(
              '@defer (on idle; hydrate         on viewport, hover; hydrate    when shouldHydrate()){hello}'),
          [
            ['DeferredBlock'],
            ['ViewportDeferredTrigger', null],
            ['HoverDeferredTrigger', null],
            ['BoundDeferredTrigger', 'shouldHydrate()'],
            ['IdleDeferredTrigger'],
            ['Text', 'hello'],
          ]);
    });

    test('should parse a complete example', () {
      expect(
          humanizeHtml(
              '@defer (when isVisible() && foo; on hover(button), timer(10s), idle, immediate, '
              'interaction(button), viewport(container); prefetch on immediate; '
              'prefetch when isDataLoaded(); hydrate when shouldHydrate(); hydrate on viewport){'
              '<calendar-cmp [date]="current"/>}@loading (minimum 1s; after 100ms){Loading...}'
              '@placeholder (minimum 500){Placeholder content!}'
              '@error {Loading failed :(}'),
          [
            ['DeferredBlock'],
            ['BoundDeferredTrigger', 'shouldHydrate()'],
            ['ViewportDeferredTrigger', null],
            ['BoundDeferredTrigger', 'isVisible() && foo'],
            ['HoverDeferredTrigger', 'button'],
            ['TimerDeferredTrigger', 10000],
            ['IdleDeferredTrigger'],
            ['ImmediateDeferredTrigger'],
            ['InteractionDeferredTrigger', 'button'],
            ['ViewportDeferredTrigger', 'container'],
            ['ImmediateDeferredTrigger'],
            ['BoundDeferredTrigger', 'isDataLoaded()'],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['BoundAttribute', BindingType.Property, 'date', 'current'],
            ['DeferredBlockPlaceholder', 'minimum 500ms'],
            ['Text', 'Placeholder content!'],
            ['DeferredBlockLoading', 'after 100ms', 'minimum 1000ms'],
            ['Text', 'Loading...'],
            ['DeferredBlockError'],
            ['Text', 'Loading failed :('],
          ]);
    });

    test('should treat blocks as plain text inside ngNonBindable', () {
      expect(
          humanizeHtml('<div ngNonBindable>'
              '@defer (when isVisible() && foo; on hover(button), timer(10s), idle, immediate, '
              'interaction(button), viewport(container); prefetch on immediate; '
              'prefetch when isDataLoaded(); hydrate when shouldHydrate(); hydrate on viewport){'
              '<calendar-cmp [date]="current"/>}@loading (minimum 1s; after 100ms){Loading...}'
              '@placeholder (minimum 500){Placeholder content!}'
              '@error {Loading failed :(}'
              '</div>'),
          [
            ['Element', 'div'],
            ['TextAttribute', 'ngNonBindable', ''],
            [
              'Text',
              '@defer (when isVisible() && foo; on hover(button), timer(10s), idle, immediate, '
                  'interaction(button), viewport(container); prefetch on immediate; '
                  'prefetch when isDataLoaded(); hydrate when shouldHydrate(); hydrate on viewport){',
            ],
            ['Element', 'calendar-cmp', '#selfClosing'],
            ['TextAttribute', '[date]', 'current'],
            ['Text', '}'],
            ['Text', '@loading (minimum 1s; after 100ms){'],
            ['Text', 'Loading...'],
            ['Text', '}'],
            ['Text', '@placeholder (minimum 500){'],
            ['Text', 'Placeholder content!'],
            ['Text', '}'],
            ['Text', '@error {'],
            ['Text', 'Loading failed :('],
            ['Text', '}'],
          ]);
    });

    test('should parse triggers with implied target elements', () {
      expect(
          humanizeHtml(
              '@defer (on hover, interaction, viewport; prefetch on hover, interaction, viewport) {hello}'
              '@placeholder {<implied-trigger/>}'),
          [
            ['DeferredBlock'],
            ['HoverDeferredTrigger', null],
            ['InteractionDeferredTrigger', null],
            ['ViewportDeferredTrigger', null],
            ['HoverDeferredTrigger', null],
            ['InteractionDeferredTrigger', null],
            ['ViewportDeferredTrigger', null],
            ['Text', 'hello'],
            ['DeferredBlockPlaceholder'],
            ['Element', 'implied-trigger', '#selfClosing'],
          ]);
    });

    test('should parse a viewport trigger with an options parameter', () {
      expect(
          humanizeHtml(
              '@defer (on viewport({trigger: foo, rootMargin: "123px", scrollMargin: "456px", threshold: [1, 2, 3]})){hello}'),
          [
            ['DeferredBlock'],
            [
              'ViewportDeferredTrigger',
              'foo',
              '{rootMargin: "123px", scrollMargin: "456px", threshold: [1, 2, 3]}',
            ],
            ['Text', 'hello'],
          ]);
    });

    test('should parse a viewport trigger with an options parameter, but without a trigger',
        () {
      expect(humanizeHtml('@defer (on viewport({rootMargin: "123px"})){hello}'), [
        ['DeferredBlock'],
        ['ViewportDeferredTrigger', null, '{rootMargin: "123px"}'],
        ['Text', 'hello'],
      ]);
    });

    test('should expose the triggers through DeferredBlockTriggers', () {
      final block = parseR3(
              '@defer (when ready; on idle, timer(2s); prefetch on immediate; hydrate never){x}')
          .nodes[0] as t.DeferredBlock;
      expect(block.triggers.when, isNotNull);
      expect(block.triggers.idle, isNotNull);
      expect(block.triggers.timer!.delay, 2000);
      expect(block.prefetchTriggers.immediate, isNotNull);
      expect(block.hydrateTriggers.never, isNotNull);
      expect(block.triggers.hover, isNull);
    });

    group('block validations', () {
      test('should report syntax error in `when` trigger', () {
        expectError('@defer (when isVisible#){hello}', 'Invalid character [#]');
      });

      test('should report unrecognized trigger', () {
        expectError('@defer (unknown visible()){hello}', 'Unrecognized trigger');
      });

      test('should report content before a connected block', () {
        expectError('@defer {hello} <br> @placeholder {placeholder}',
            '@placeholder block can only be used after an @defer block');
      });

      test('should report connected defer blocks used without a defer block', () {
        expectError('@placeholder {placeholder}',
            '@placeholder block can only be used after an @defer block');
        expectError(
            '@loading {loading}', '@loading block can only be used after an @defer block');
        expectError('@error {error}',
            '@error block can only be used after an @defer or @boundary block');
      });

      test('should report multiple placeholder blocks', () {
        expectError('@defer {hello} @placeholder {p1} @placeholder {p2}',
            '@defer block can only have one @placeholder block');
      });

      test('should report multiple loading blocks', () {
        expectError('@defer {hello} @loading {l1} @loading {l2}',
            '@defer block can only have one @loading block');
      });

      test('should report multiple error blocks', () {
        expectError('@defer {hello} @error {e1} @error {e2}',
            '@defer block can only have one @error block');
      });

      test('should report unrecognized parameter in placeholder block', () {
        expectError('@defer {hello} @placeholder (unknown 100ms) {hi}',
            'Unrecognized parameter in @placeholder block: "unknown 100ms"');
      });

      test('should report unrecognized parameter in loading block', () {
        expectError('@defer {hello} @loading (unknown 100ms) {hi}',
            'Unrecognized parameter in @loading block: "unknown 100ms"');
      });

      test('should report any parameter usage in error block', () {
        expectError('@defer {hello} @error (foo) {hi}', '@error block cannot have parameters');
      });

      test('should report if minimum placeholder time cannot be parsed', () {
        expectError('@defer {hello} @placeholder (minimum 123abc) {hi}',
            'Could not parse time value of parameter "minimum"');
      });

      test('should report if minimum loading time cannot be parsed', () {
        expectError('@defer {hello} @loading (minimum 123abc) {hi}',
            'Could not parse time value of parameter "minimum"');
      });

      test('should report if after loading time cannot be parsed', () {
        expectError('@defer {hello} @loading (after 123abc) {hi}',
            'Could not parse time value of parameter "after"');
      });

      test('should report unrecognized `on` trigger', () {
        expectError('@defer (on foo) {hello}', 'Unrecognized trigger type "foo"');
      });

      test('should report missing comma after unparametarized `on` trigger', () {
        expectError('@defer (on hover idle) {hello}', 'Unexpected token');
      });

      test('should report missing comma after parametarized `on` trigger', () {
        expectError('@defer (on viewport(button) idle) {hello}', 'Unexpected token');
      });

      test('should report mutliple commas after between `on` triggers', () {
        expectError('@defer (on viewport(button), , idle) {hello}', 'Unexpected token');
      });

      test('should report unclosed parenthesis in `on` trigger', () {
        expectError('@defer (on viewport(button) {hello}', 'Incomplete block "defer"');
      });

      test('should report incorrect closing parenthesis in `on` trigger', () {
        expectError('@defer (on viewport(but)ton) {hello}', 'Unexpected token');
      });

      test('should report stray closing parenthesis in `on` trigger', () {
        expectError('@defer (on idle)) {hello}', 'Unexpected character "EOF"');
      });

      test('should report non-identifier token usage in `on` trigger', () {
        expectError('@defer (on 123) {hello}', 'Unexpected token');
      });

      test('should report if identifier is not followed by an opening parenthesis', () {
        expectError('@defer (on viewport[]) {hello}', 'Unexpected token');
      });

      test('should allow optional parameter on `idle` trigger and parse timeout', () {
        expect(humanizeHtml('@defer (on idle(100)){hello}'), [
          ['DeferredBlock'],
          ['IdleDeferredTrigger', 100],
          ['Text', 'hello'],
        ]);
      });

      test('should report if `idle` trigger value cannot be parsed', () {
        expectError('@defer (on idle(123abc)) {hello}',
            'Could not parse time value of trigger "idle"');
      });

      test('should report if `idle` trigger has more than one parameter', () {
        expectError('@defer (on idle(a, b)) {hello}',
            '"idle" trigger can only have zero or one parameters');
      });

      test('should report if no parameters are passed into `timer` trigger', () {
        expectError(
            '@defer (on timer) {hello}', '"timer" trigger must have exactly one parameter');
      });

      test('should report if `timer` trigger value cannot be parsed', () {
        expectError('@defer (on timer(123abc)) {hello}',
            'Could not parse time value of trigger "timer"');
      });

      test('should report if `interaction` trigger has more than one parameter', () {
        expectError('@defer (on interaction(a, b)) {hello}',
            '"interaction" trigger can only have zero or one parameters');
      });

      test('should report if parameters are passed to `immediate` trigger', () {
        expectError(
            '@defer (on immediate(1)) {hello}', '"immediate" trigger cannot have parameters');
      });

      test('should report if `hover` trigger has more than one parameter', () {
        expectError('@defer (on hover(a, b)) {hello}',
            '"hover" trigger can only have zero or one parameters');
      });

      test('should report if `viewport` trigger has more than one parameter', () {
        expectError('@defer (on viewport(a, b)) {hello}',
            '"viewport" trigger can only have zero or one parameters');
      });

      test('should report if `viewport` trigger with an object literal parameter has a "trigger" that is not an identifier',
          () {
        expectError('@defer (on viewport({trigger: "str"})) {hello}',
            '"trigger" option of the "viewport" trigger must be an identifier');
      });

      test('should report if `viewport` trigger has a variable options parameter', () {
        expectError('@defer (on viewport({threshold: [1, someVar, 3]})) {hello}',
            'Options of the "viewport" trigger must be an object literal containing only literal values');
      });

      test('should report if `viewport` trigger options parameter contains the `root` property',
          () {
        expectError('@defer (on viewport({root: foo})) {hello}',
            'The "root" option is not supported in the options parameter of the "viewport" trigger');
      });

      test('should report duplicate when triggers', () {
        expectError('@defer (when isVisible(); when somethingElse()) {hello}',
            'Duplicate "when" trigger is not allowed');
      });

      test('should report duplicate on triggers', () {
        expectError('@defer (on idle; when isVisible(); on timer(10), idle) {hello}',
            'Duplicate "idle" trigger is not allowed');
      });

      test('should report duplicate prefetch when triggers', () {
        expectError('@defer (prefetch when isVisible(); prefetch when somethingElse()) {hello}',
            'Duplicate "when" trigger is not allowed');
      });

      test('should report duplicate prefetch on triggers', () {
        expectError(
            '@defer (prefetch on idle; prefetch when isVisible(); prefetch on timer(10), idle) {hello}',
            'Duplicate "idle" trigger is not allowed');
      });

      test('should report multiple minimum parameters on a placeholder block', () {
        expectError('@defer {hello} @placeholder (minimum 1s; minimum 500ms) {placeholder}',
            '@placeholder block can only have one "minimum" parameter');
      });

      test('should report multiple minimum parameters on a loading block', () {
        expectError('@defer {hello} @loading (minimum 1s; minimum 500ms) {loading}',
            '@loading block can only have one "minimum" parameter');
      });

      test('should report multiple after parameters on a loading block', () {
        expectError('@defer {hello} @loading (after 1s; after 500ms) {loading}',
            '@loading block can only have one "after" parameter');
      });

      test('should report parameter passed to hydrate trigger with reference-based equivalent',
          () {
        expectError('@defer (on interaction(button); hydrate on interaction(button)) {hello}',
            'Hydration trigger "interaction" cannot have parameters');
      });

      test('should not report missing reference on hydrate trigger', () {
        expect(() => parseR3('@defer (on immediate; hydrate on viewport) {hello}'),
            returnsNormally);
      });

      test('should report never trigger used without `hydrate`', () {
        expectError('@defer (on immediate; never) {hello}', 'Unrecognized trigger');
        expectError('@defer (on immediate; prefetch never) {hello}', 'Unrecognized trigger');
      });

      test('should report `hydrate never` used with additonal characters', () {
        expectError('@defer (hydrate never, and thank you) {hello}', 'Unrecognized trigger');
      });

      test('should not report an error when `hydrate never` is used with additonal blocks',
          () {
        expect(() => parseR3('@defer (hydrate never; on idle;) {hello}'), returnsNormally);
        expect(() => parseR3('@defer(hydrate never ; on idle ;) {hello}'), returnsNormally);
        expect(() => parseR3('@defer(\n        on idle;\n        hydrate never) {hello}'),
            returnsNormally);
      });

      test('should report when `hydrate never` is used together with another `hydrate` trigger',
          () {
        expectError('@defer (hydrate never; hydrate when shouldHydrate()) {hello}',
            'Cannot specify additional `hydrate` triggers if `hydrate never` is present');
        expectError('@defer (hydrate when shouldHydrate(); hydrate never) {hello}',
            'Cannot specify additional `hydrate` triggers if `hydrate never` is present');
      });
    });
  });

  group('switch blocks', () {
    test('should parse a switch block', () {
      expect(humanizeHtml('''
          @switch (cond.kind) {
            @case (x()) { X case }
            @case ('hello') {<button>Y case</button>}
            @case (42) { Z case }
            @default { No case matched }
          }
        '''), [
        ['SwitchBlock', 'cond.kind'],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', 'x()'],
        ['Text', ' X case '],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', '"hello"'],
        ['Element', 'button'],
        ['Text', 'Y case'],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', '42'],
        ['Text', ' Z case '],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', null],
        ['Text', ' No case matched '],
      ]);
    });

    test('should parse a switch block with a default never case', () {
      expect(humanizeHtml('''
        @switch (cond.kind) {
          @default never;
        }
      '''), [
        ['SwitchBlock', 'cond.kind'],
        ['SwitchExhaustiveCheck']
      ]);
      expect(humanizeHtml('''
        @switch (cond.kind) {
          @default                              never;
        }
      '''), [
        ['SwitchBlock', 'cond.kind'],
        ['SwitchExhaustiveCheck']
      ]);
    });

    test('should parse multiple case blocks in a switch block', () {
      expect(humanizeHtml('''
          @switch (cond) {
            @case ('a') @case('b') @case('c') @case('d') { ABCD case }
            @case ('z') { Z case }
            @default { No case matched }
          }
        '''), [
        ['SwitchBlock', 'cond'],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', '"a"'],
        ['SwitchBlockCase', '"b"'],
        ['SwitchBlockCase', '"c"'],
        ['SwitchBlockCase', '"d"'],
        ['Text', ' ABCD case '],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', '"z"'],
        ['Text', ' Z case '],
        ['SwitchBlockCaseGroup'],
        ['SwitchBlockCase', null],
        ['Text', ' No case matched '],
      ]);
    });

    group('validations', () {
      test('should report syntax error in switch expression', () {
        expectError('''
          @switch (cond/.kind) {
            @case (x()) {X case}
            @default {No case matched}
          }
        ''', 'Parser Error: Unexpected token .');
      });

      test('should report syntax error in case expression', () {
        expectError('''
          @switch (cond) {
            @case (x/.y) {X case}
          }
        ''', 'Parser Error: Unexpected token .');
      });

      test('should report if a block different from "case" and "default" is used in a switch',
          () {
        final result = parseR3('''
              @switch (cond) {
                @case (x()) {X case}
                @if (true) {Foo}
              }
            ''', ignoreError: true);
        final switchNode = result.nodes[0] as t.SwitchBlock;
        expect(result.errors.map((e) => e.msg).toList(),
            ['@switch block can only contain @case and @default blocks']);
        expect(switchNode.unknownBlocks.map((b) => b.name).toList(), ['if']);
      });

      test('should report if @case or @default is used outside of a switch block', () {
        expectError('@case (foo) {}', 'Unrecognized block @case');
        expectError('@default {}', 'Unrecognized block @default');
      });

      test('should report if a switch has no parameters', () {
        expectError('''
          @switch {
            @case (1) {case}
          }
        ''', '@switch block must have exactly one parameter');
      });

      test('should report if a switch has more than one parameter', () {
        expectError('''
          @switch (foo; bar) {
            @case (1) {case}
          }
        ''', '@switch block must have exactly one parameter');
      });

      test('should report if a case has no parameters', () {
        expectError('''
          @switch (cond) {
            @case {case}
          }
        ''', '@case block must have exactly one parameter');
        expectError('''
          @switch (cond) {
            @case (            ) {case}
          }
        ''', '@case block must have exactly one parameter');
      });

      test('should report if a case has more than one parameter', () {
        expectError('''
          @switch (cond) {
            @case (foo; bar) {case}
          }
        ''', '@case block must have exactly one parameter');
      });

      test('should report if a switch has multiple default blocks', () {
        expectError('''
          @switch (cond) {
            @case (foo) {foo}
            @default {one}
            @default {two}
          }
        ''', '@switch block can only have one @default block');
      });

      test('should report if a default block has parameters', () {
        expectError('''
          @switch (cond) {
            @case (foo) {foo}
            @default (bar) {bar}
          }
        ''', '@default block cannot have parameters');
      });

      test('should report if in a @switch block a @default never block has a body', () {
        expectError('''
          @switch (cond) {
            @default never {nope}
          }
        ''', '@default block with "never" parameter cannot have a body');
      });

      test('should report if a switch fallthrough case is followed by a @default never block',
          () {
        expectError('''
          @switch (cond) {
            @case (foo)
            @default never;
          }
        ''',
            'A @case block with no body cannot be followed by a @default block with "never" parameter');
      });

      test('should throw if @default never is not the last case in a switch block', () {
        expectError('''
          @switch (cond) {
            @default never;
            @case (foo) {foo}
          }
        ''', '@default block with "never" parameter must be the last case in a switch');
      });

      test('should throw if a semicolon is missing after @default never', () {
        expectError('''
          @switch (cond) {
            @default never
          }
        ''', 'Incomplete block "default never"');
      });
    });
  });

  group('for loop blocks', () {
    test('should parse a for loop block', () {
      expect(humanizeHtml('''
        @for (item of items.foo.bar; track item.id) {
          {{ item }}
        } @empty {
          There were no items in the list.
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
        ['ForLoopBlockEmpty'],
        ['Text', ' There were no items in the list. '],
      ]);
    });

    test('should parse a for loop block with optional parentheses', () {
      expect(humanizeHtml('''
        @for ((item of items.foo.bar); track item.id){
          {{ item }}
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
      ]);
      expect(humanizeHtml('''
        @for ((   ( (item of items.foo.bar()) )   ); track item.id) {
          {{ item }}
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar()', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
      ]);
    });

    test('should parse a for loop block with let parameters', () {
      expect(humanizeHtml(r'''
        @for (item of items.foo.bar; track item.id; let idx = $index, f = $first, c = $count; let l = $last, ev = $even, od = $odd) {
          {{ item }}
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['Variable', 'idx', r'$index'],
        ['Variable', 'f', r'$first'],
        ['Variable', 'c', r'$count'],
        ['Variable', 'l', r'$last'],
        ['Variable', 'ev', r'$even'],
        ['Variable', 'od', r'$odd'],
        ['BoundText', ' {{ item }} '],
      ]);
    });

    test('should parse a for loop block with newlines in its let parameters', () {
      expect(
          humanizeHtml('@for (item of items.foo.bar; track item.id; let\nidx = \$index,\n'
              'f = \$first,\nc = \$count) {{{ item }}}'),
          [
            ['ForLoopBlock', 'items.foo.bar', 'item.id'],
            ['Variable', 'item', r'$implicit'],
            ..._forImplicitVars,
            ['Variable', 'idx', r'$index'],
            ['Variable', 'f', r'$first'],
            ['Variable', 'c', r'$count'],
            ['BoundText', '{{ item }}'],
          ]);
    });

    test('should parse nested for loop blocks', () {
      expect(humanizeHtml('''
        @for (item of items.foo.bar; track item.id) {
          {{ item }}

          <div>
            @for (subitem of item.items; track subitem.id) {<h1>{{subitem}}</h1>}
          </div>
        } @empty {
          There were no items in the list.
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
        ['Element', 'div'],
        ['ForLoopBlock', 'item.items', 'subitem.id'],
        ['Variable', 'subitem', r'$implicit'],
        ..._forImplicitVars,
        ['Element', 'h1'],
        ['BoundText', '{{ subitem }}'],
        ['ForLoopBlockEmpty'],
        ['Text', ' There were no items in the list. '],
      ]);
    });

    test('should parse a for loop block with a function call in the `track` expression',
        () {
      expect(humanizeHtml('''
        @for (item of items.foo.bar; track trackBy(item.id, 123)) {
          {{ item }}
        }
      '''), [
        ['ForLoopBlock', 'items.foo.bar', 'trackBy(item.id, 123)'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
      ]);
    });

    test('should parse a for loop block with newlines in its expression', () {
      expect(
          humanizeHtml(
              '\n        @for (item\nof\nitems.foo.bar; track item.id +\nfoo) {{{ item }}}\n      '),
          [
            ['ForLoopBlock', 'items.foo.bar', 'item.id + foo'],
            ['Variable', 'item', r'$implicit'],
            ..._forImplicitVars,
            ['BoundText', '{{ item }}'],
          ]);
      expect(
          humanizeHtml(
              '\n        @for ((item\nof\nitems.foo.bar); track (item.id +\nfoo)) {{{ item }}}\n      '),
          [
            ['ForLoopBlock', 'items.foo.bar', '(item.id + foo)'],
            ['Variable', 'item', r'$implicit'],
            ..._forImplicitVars,
            ['BoundText', '{{ item }}'],
          ]);
    });

    test('should parse for loop block expression containing new lines', () {
      expect(humanizeHtml('''
        @for (item of [
          { id: 1 },
          { id: 2 }
        ]; track item.id) {
          {{ item }}
        }
      '''), [
        ['ForLoopBlock', '[{id: 1}, {id: 2}]', 'item.id'],
        ['Variable', 'item', r'$implicit'],
        ..._forImplicitVars,
        ['BoundText', ' {{ item }} '],
      ]);
    });

    group('validations', () {
      test('should report if for loop does not have an expression', () {
        expectError('@for {hello}', '@for loop does not have an expression');
      });

      test('should report if for loop does not have a tracking expression', () {
        expectError('@for (a of b) {hello}', '@for loop must have a "track" expression');
        expectError(
            '@for (a of b; track      ) {hello}', '@for loop must have a "track" expression');
      });

      test('should report mismatching optional parentheses around for loop expression', () {
        expectError('@for ((a of b; track c) {hello}', 'Unclosed parentheses in expression');
        expectError('@for ((a of b(); track c) {hello}', 'Unexpected end of expression: b(');
        expectError('@for (a of b); track c) {hello}', 'Unexpected character "EOF"');
      });

      test('should report unrecognized for loop parameters', () {
        expectError(
            '@for (a of b; foo bar) {hello}', 'Unrecognized @for loop parameter "foo bar"');
      });

      test('should report multiple `track` parameters', () {
        expectError('@for (a of b; track c; track d) {hello}',
            '@for loop can only have one "track" expression');
      });

      test('should report invalid for loop expression', () {
        const errorPattern =
            'Cannot parse expression. @for loop expression must match the pattern "<identifier> of <expression>"';
        expectError('@for (//invalid of items) {hello}', errorPattern);
        expectError('@for (item) {hello}', errorPattern);
        expectError('@for (item in items) {hello}', errorPattern);
        expectError('@for (item of    ) {hello}', errorPattern);
      });

      test('should report syntax error in for loop expression', () {
        expectError('@for (item of items#foo) {hello}', "Unexpected token '#foo'");
      });

      test('should report for loop with multiple `empty` blocks', () {
        expectError('''
          @for (a of b; track a) {
            Main
          } @empty {
            Empty one
          } @empty {
            Empty two
          }
        ''', '@for loop can only have one @empty block');
      });

      test('should report empty block with parameters', () {
        expectError('''
          @for (a of b; track a) {
            main
          } @empty (foo) {
            empty
          }
        ''', '@empty block cannot have parameters');
      });

      test('should content between @for and @empty blocks', () {
        expectError('''
          @for (a of b; track a) {
            main
          } <div></div> @empty {
            empty
          }
        ''', '@empty block can only be used after an @for block');
      });

      test('should report an empty block used without a @for loop block', () {
        expectError('@empty {hello}', '@empty block can only be used after an @for block');
      });

      test('should report a pipe in a track expression', () {
        expectError('@for (item of items; track item.id | json) {}',
            'Cannot use pipes in track expressions');
      });

      test('should report an empty `let` parameter', () {
        expectError('@for (item of items.foo.bar; track item.id; let ) {}',
            'Invalid @for loop "let" parameter. Parameter should match the pattern "<name> = <variable name>"');
      });

      test('should report an invalid `let` parameter', () {
        expectError(r'@for (item of items.foo.bar; track item.id; let i = $index, $odd) {}',
            'Invalid @for loop "let" parameter. Parameter should match the pattern "<name> = <variable name>"');
      });

      test('should an unknown variable in a `let` parameter', () {
        expectError(r'@for (item of items.foo.bar; track item.id; let foo = $foo) {}',
            r'Unknown "let" parameter variable "$foo". The allowed variables are:');
      });

      test('should report duplicate `let` parameter variables', () {
        expectError(
            r'@for (item of items.foo.bar; track item.id; let i = $index, f = $first, i = $index) {}',
            r'Duplicate "let" parameter variable "$index"');
        expectError(r'@for (item of items.foo.bar; track item.id; let $index = $index) {}',
            r'Duplicate "let" parameter variable "$index"');
      });

      test('should report an item name that conflicts with the implicit context variables',
          () {
        for (final varName in [r'$index', r'$count', r'$first', r'$last', r'$even', r'$odd']) {
          expectError('@for ($varName of items; track \$index) {}',
              r'@for loop item name cannot be one of $index, $first, $last, $even, $odd, $count');
        }
      });

      test('should report a context variable alias that is the same as the variable name',
          () {
        expectError(r'@for (item of items; let item = $index; track $index) {}',
            'Invalid @for loop "let" parameter. Variable cannot be called "item"');
      });
    });
  });

  group('if blocks', () {
    test('should parse an if block', () {
      expect(humanizeHtml('''
        @if (cond.expr; as foo) {
          Main case was true!
        } @else if (other.expr) {
          Extra case was true!
        } @else {
          False case!
        }
        '''), [
        ['IfBlock'],
        ['IfBlockBranch', 'cond.expr'],
        ['Variable', 'foo', 'foo'],
        ['Text', ' Main case was true! '],
        ['IfBlockBranch', 'other.expr'],
        ['Text', ' Extra case was true! '],
        ['IfBlockBranch', null],
        ['Text', ' False case! '],
      ]);
    });

    test('should parse an if block with optional parentheses', () {
      expect(humanizeHtml('''
        @if ((cond.expr)) {
          Main case was true!
        } @else if ((other.expr)) {
          Extra case was true!
        } @else {
          False case!
        }
        '''), [
        ['IfBlock'],
        ['IfBlockBranch', '(cond.expr)'],
        ['Text', ' Main case was true! '],
        ['IfBlockBranch', '(other.expr)'],
        ['Text', ' Extra case was true! '],
        ['IfBlockBranch', null],
        ['Text', ' False case! '],
      ]);
    });

    test('should parse nested if blocks', () {
      expect(humanizeHtml('@if (a) {@if (a1) {a1} @else {b1}} @else {b}'), [
        ['IfBlock'],
        ['IfBlockBranch', 'a'],
        ['IfBlock'],
        ['IfBlockBranch', 'a1'],
        ['Text', 'a1'],
        ['IfBlockBranch', null],
        ['Text', 'b1'],
        ['IfBlockBranch', null],
        ['Text', 'b'],
      ]);
    });

    test('should parse an else if block with multiple spaces', () {
      expect(humanizeHtml('@if (a) {a} @else      if (b) {b}'), [
        ['IfBlock'],
        ['IfBlockBranch', 'a'],
        ['Text', 'a'],
        ['IfBlockBranch', 'b'],
        ['Text', 'b'],
      ]);
    });

    test('should parse an else if block with a tab between `else` and `if`', () {
      expect(humanizeHtml('@if (a) {a} @else\tif (b) {b}'), [
        ['IfBlock'],
        ['IfBlockBranch', 'a'],
        ['Text', 'a'],
        ['IfBlockBranch', 'b'],
        ['Text', 'b'],
      ]);
    });

    test('should parse an if block containing comments between the branches', () {
      expect(humanizeHtml('@if (a) {a} <!-- c1 --> @else if (b) {b} <!-- c2 --> @else {c}'), [
        ['IfBlock'],
        ['IfBlockBranch', 'a'],
        ['Text', 'a'],
        ['IfBlockBranch', 'b'],
        ['Text', 'b'],
        ['IfBlockBranch', null],
        ['Text', 'c'],
      ]);
    });

    test('should parse an else if block with an aliased expression', () {
      expect(humanizeHtml('''
        @if (cond.expr; as foo) {
          Main case was true!
        } @else if (other.expr; as bar) {
          Other case was true!
        }
        '''), [
        ['IfBlock'],
        ['IfBlockBranch', 'cond.expr'],
        ['Variable', 'foo', 'foo'],
        ['Text', ' Main case was true! '],
        ['IfBlockBranch', 'other.expr'],
        ['Variable', 'bar', 'bar'],
        ['Text', ' Other case was true! '],
      ]);
    });

    group('validations', () {
      test('should report an if block without a condition', () {
        expectError('@if {hello}', 'Conditional block does not have an expression');
        expectError('@if (      ) {hello}', 'Conditional block does not have an expression');
      });

      test('should report an unknown parameter in an if block', () {
        expectError('@if (foo; bar) {hello}', 'Unrecognized conditional parameter "bar"');
      });

      test('should report an unknown parameter in an else if block', () {
        expectError('@if (foo) {hello} @else if (bar; baz) {goodbye}',
            'Unrecognized conditional parameter "baz"');
      });

      test('should report an if block that has multiple `as` expressions', () {
        expectError(
            '@if (foo; as foo; as bar) {hello}', 'Conditional can only have one "as" expression');
      });

      test('should report an else if block with a newline in the name', () {
        expectError('@if (foo) {hello} @else\nif (bar) {goodbye}', 'Unrecognized block @else\nif');
      });

      test('should report an @else if block used without an @if block', () {
        expectError('@else if (foo) {hello}',
            '@else if block can only be used after an @if or @else if block');
      });

      test('should report an @else block used without an @if block', () {
        expectError(
            '@else (foo) {hello}', '@else block can only be used after an @if or @else if block');
      });

      test('should report content between an @if and @else if block', () {
        expectError('@if (foo) {hello} <div></div> @else if (bar) {goodbye}',
            '@else if block can only be used after an @if or @else if block');
      });

      test('should report content between an @if and @else block', () {
        expectError('@if (foo) {hello} <div></div> @else {goodbye}',
            '@else block can only be used after an @if or @else if block');
      });

      test('should report an else block with parameters', () {
        expectError(
            '@if (foo) {hello} @else (bar) {goodbye}', '@else block cannot have parameters');
      });

      test('should report a conditional with multiple else blocks', () {
        expectError('@if (foo) {hello} @else {goodbye} @else {goodbye again}',
            'Conditional can only have one @else block');
      });

      test('should report an else if block after an else block', () {
        expectError('@if (foo) {hello} @else {goodbye} @else (if bar) {goodbye again}',
            '@else block must be last inside the conditional');
      });

      test('should throw if "as" expression is not a valid identifier', () {
        expectError('@if (foo; as foo && bar) {hello}',
            '"as" expression must be a valid JavaScript identifier');
      });

      test('should report consecutive @if statements without a block in between', () {
        expectError('@if (foo) @if (bar) {hello}', 'Incomplete block "if"');
      });
    });
  });

  group('@let declarations', () {
    test('should parse a let declaration', () {
      expect(humanizeHtml('@let foo = 123 + 456;'), [
        ['LetDeclaration', 'foo', '123 + 456']
      ]);
    });

    test('should parse multiple let declarations mixed with elements', () {
      expect(humanizeHtml('@let a = 1;<div>@let b = a + 1;{{b}}</div>'), [
        ['LetDeclaration', 'a', '1'],
        ['Element', 'div'],
        ['LetDeclaration', 'b', 'a + 1'],
        ['BoundText', '{{ b }}'],
      ]);
    });

    test('should report syntax errors in the let declaration value', () {
      expectError('@let foo = {one: 1;',
          'Parser Error: Missing expected } at the end of the expression [{one: 1]');
    });

    test('should report a let declaration with no value', () {
      expectError('@let foo =  ;', '@let declaration value cannot be empty');
    });

    test('should produce a text node when @let is used inside ngNonBindable', () {
      expect(humanizeHtml('<div ngNonBindable>@let foo = 123;</div>'), [
        ['Element', 'div'],
        ['TextAttribute', 'ngNonBindable', ''],
        ['Text', '@let foo = 123;'],
      ]);
    });
  });

  group('ng-container', () {
    test('should report an error for attribute bindings on ng-container', () {
      final errors = parseR3("<ng-container [attr.title]=\"'test'\"></ng-container>",
              ignoreError: true)
          .errors;
      expect(errors.length, 1);
      expect(errors[0].msg,
          'Attribute bindings are not supported on ng-container. Use property bindings instead.');
    });

    test('should not report an error on non-attr bindings on ng-container', () {
      final errors = parseR3('<ng-container *ngIf"test" [ngTemplateOutlet]="foo"></ng-container>',
              ignoreError: true)
          .errors;
      expect(errors, isEmpty);
    });
  });

  group('@content blocks', () {
    test('should parse a valid @content block', () {
      expect(humanizeHtml('''
        @content(icon) {
          <span>Icon content</span>
        }
      '''), [
        ['ContentBlock', 'icon'],
        ['Element', 'span'],
        ['Text', 'Icon content'],
      ]);
    });

    test('should error on invalid name', () {
      expectError('@content(inv-alid) {}', '@content name must be a valid JavaScript identifier');
    });

    test('should error if @content block has missing parameter', () {
      expectError('@content {}', '@content block must have one or two parameters');
    });

    test('should error if @content block has multiple parameters', () {
      expectError('@content(icon, text) {}', '@content block must have exactly one name parameter');
    });

    test('should parse a valid @content block with variables', () {
      expect(humanizeHtml('''
        @content(icon; let a, b) {
          <span>Icon content</span>
        }
      '''), [
        ['ContentBlock', 'icon'],
        ['Variable', 'a', ''],
        ['Variable', 'b', ''],
        ['Element', 'span'],
        ['Text', 'Icon content'],
      ]);
    });

    test('should error if a variable is assigned a value', () {
      expectError(
          '@content(icon; let a = 123) {}', '@content block variables cannot be assigned a value');
      expectError('@content(icon; let a, b = something) {}',
          '@content block variables cannot be assigned a value');
    });

    test('should error on invalid variable name', () {
      expectError('@content(icon; let inv-alid) {}',
          'Variable name "inv-alid" must be a valid JavaScript identifier');
      expectError('@content(icon; let a, inv-alid) {}',
          'Variable name "inv-alid" must be a valid JavaScript identifier');
    });
  });

  group('unknown blocks', () {
    test('should produce an UnknownBlock for a supported block used out of context', () {
      final result = parseR3('@case (foo) {bar}', ignoreError: true);
      expect(humanize(result.nodes), [
        ['UnknownBlock', 'case']
      ]);
      expect(result.errors.single.msg, contains('Unrecognized block @case'));
    });

    test('should treat unsupported @-names as text', () {
      expect(humanizeHtml('@foo {bar}', ignoreError: true).first, ['Text', '@foo ']);
    });
  });
}
