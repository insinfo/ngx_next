import '../app_spec.dart';
import '../build.dart';
import '../ui.dart';
import 'package:playwright/playwright.dart' show WaitUntilState;

final showcase = AppSpec(
  'showcase',
  angularRef: true,
  knownAngularDifferences: [
    KnownDifference(RegExp('.'), RegExp(r'^\s*"(\[b, c, d\]|b,c,d) · hello"$'),
        'interpolating a List uses Dart\'s toString ("[b, c, d]"), Angular JavaScript\'s ("b,c,d")'),
    KnownDifference(RegExp('.'), RegExp(r'^\s*(<b>|"slotted")$'),
        'content of a ShadowDom component without <ng-content> is dropped instead of staying in the host '
        'element for its native <slot> (test/core/shadow_dom/shadow_dom_content_test.dart)',
        bug: true),
  ],
  knownVariantDifferences: [
    KnownVariantDifference(Mode.ssr, RegExp('.'), 0.002,
        'the ShadowDom component\'s styles, unscoped, stay in the document head after SSR (the server renders '
        'ShadowDom components as Emulated without shimming their styles, as Angular 22\'s DomRendererFactory2 '
        'does with ngServerMode), so `.box` outside the component is styled too'),
  ],
  flows: [
    Flow('initial', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectCount('app-todo-list li', 3);
      await ui.expectText('.summary', '2 items left · showing all');
      await ui.expectText('#counter .value', '0');
      await ui.expectText('.log', 'effect: count is 0');
      await ui.expectText('#p-date', 'Friday, March 15, 2024 · 13:45:30 · Mar 15, 2024, 1:45:30 PM');
      await ui.expectText('#p-currency', r'$1,234.50 · €1,234.50 · BRL1,234.50');
      await ui.expectCount('.placeholder', 1);
      await ui.snap('initial');
    }),
    Flow('todos', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.fill('#new-todo', 'Buy milk');
      await ui.press('#new-todo', 'Enter');
      await ui.fill('#new-todo', 'Walk the dog');
      await ui.click('#add-todo');
      await ui.expectCount('app-todo-list li', 5);
      await ui.expectText('app-todo-list li:nth-child(5) .text', '5. Walk the dog');
      await ui.expectText('.summary', '4 items left · showing all');
      await ui.click('app-todo-list li:nth-child(1) .toggle');
      await ui.expectText('.summary', '3 items left · showing all');
      // Host listener of the appHighlight directive (the click on the
      // checkbox above bubbled to its item too).
      await ui.click('app-todo-list li:nth-child(3) .text');
      await ui.expectCount('app-todo-list li.hl-on', 2);
      await ui.snap('edited');
      await ui.click('.filter:nth-child(3)');
      await ui.expectCount('app-todo-list li', 2);
      await ui.expectText('.summary', '3 items left · showing done');
      await ui.snap('filter-done');
      await ui.click('.filter:nth-child(2)');
      await ui.expectCount('app-todo-list li', 3);
      for (var i = 0; i < 3; i++) {
        await ui.click('app-todo-list li:nth-child(1) .remove');
      }
      await ui.expectCount('app-todo-list li.empty', 1);
      await ui.expectText('.summary', 'All done! · showing active');
      await ui.snap('empty');
    }),
    Flow('counter', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      for (var i = 0; i < 3; i++) {
        await ui.click('#counter .inc');
      }
      await ui.expectText('#counter .value', '3');
      await ui.click('#step');
      await ui.click('#counter .inc');
      await ui.expectText('.info', 'count=8 doubled=16 parity=even');
      await ui.expectText('#counter small', 'step 5');
      await ui.snap('step-5');
      for (var i = 0; i < 2; i++) {
        await ui.click('#counter .dec');
      }
      await ui.expectText('#counter .value', '-2');
      await ui.expectCount('app-counter.negative', 1);
      await ui.expectText('.log li:last-child', 'effect: count is -2');
      await ui.snap('negative');
      await ui.click('#reset');
      await ui.expectText('.info', 'count=0 doubled=0 parity=even');
    }),
    Flow('projection', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectCount('#card-2 .more', 0);
      await ui.click('#expand');
      await ui.expectText('#card-2 .more', 'More content, shown on demand.');
      await ui.expectText('#card-1 footer', 'footer: one');
      await ui.expectText('#card-2 footer', 'No footer.');
      final shadowText = await ui.eval("() => document.querySelector('app-shadow').shadowRoot?.querySelector('.box')?.textContent");
      if (shadowText != 'shadow ') throw FlowFailure('shadow root content: $shadowText');
      await ui.snap('expanded');
    }),
    Flow('defer', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      final splitting = !c.isAngular && c.variant!.compiler == Compiler.dart2js;
      if (splitting && c.requests().any((p) => p.endsWith('.part.js'))) {
        throw FlowFailure('the deferred part file was loaded before the @defer trigger');
      }
      await ui.expectText('.placeholder', 'Heavy component not loaded.');
      await ui.click('#load-heavy');
      await ui.expectCount('#heavy .cell', 12);
      await ui.expectText('#heavy .heavy', RegExp(r'^Heavy component loaded \(12 rows\)'));
      if (splitting && !c.requests().any((p) => p.endsWith('.part.js'))) {
        throw FlowFailure('the @defer block did not load its part file');
      }
      await ui.snap('loaded');
    }),
    Flow('event-replay', (c) async {
      // Clicks before the client script ran are replayed after hydration
      // (withEventReplay): hold back main.dart.js, click, then release it.
      final ui = c.ui;
      await ui.page.route('**/main.dart.js', (route) async {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        await route.continue_();
      });
      await ui.page.goto('${ui.origin}/', waitUntil: WaitUntilState.commit);
      await ui.page.locator('#counter .inc').click();
      await ui.page.locator('#counter .inc').click();
      await ui.expectText('#counter .value', '2');
      await ui.expectText('.info', 'count=2 doubled=4 parity=even');
    }, modes: {Mode.ssr}, angular: false),
  ],
);
