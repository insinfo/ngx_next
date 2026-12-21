import '../app_spec.dart';
import '../build.dart';
import '../ui.dart';

/// Clicks without waiting for the animations to finish (to observe them).
Future<void> _rawClick(Ui ui, String selector) => ui.page.locator(selector).click(timeout: ui.timeout);

/// i18n (build-time French translation, ICU plural, translated attribute,
/// French locale pipes), animations (`animate.enter` / `animate.leave` and a
/// legacy trigger) and `@defer` timer / `when` + prefetch triggers and an
/// `@boundary` error block.
final extras = AppSpec(
  'extras',
  serverI18n: true,
  ngxBuildArgs: const ['--translation', 'fr=i18n/messages.fr.json'],
  defines: const ['ngx.locale=fr'],
  flows: [
    Flow('initial', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectText('h1', 'Extras');
      await ui.expectText('#i18n h2', 'Internationalisation');
      await ui.expectText('#greeting', 'Bonjour Marie, bon retour !');
      await ui.expectText('#cart', 'Votre panier est vide');
      await ui.expectText('#add-cart', 'Ajouter');
      final title = await ui.eval("() => document.querySelector('#add-cart').title");
      if (title != 'Ajouter un article') throw FlowFailure('expected the translated title, got "$title"');
      await ui.expectText('#fr-date', 'vendredi 15 mars 2024 · 15/03/2024 13:45');
      await ui.expectText('#fr-number', '1 234 567,89 · 1 234,50 €');
      await ui.expectText('#timer-content', 'loaded after a timer');
      await ui.expectText('#anim-done', 'transitions done: 1');
      await ui.snap('initial');
    }),
    Flow('i18n-plural', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.click('#add-cart');
      await ui.expectText('#cart', 'Un article dans votre panier');
      await ui.click('#add-cart');
      await ui.click('#add-cart');
      await ui.expectText('#cart', '3 articles dans votre panier');
      await ui.snap('three');
    }),
    Flow('animations', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      // animate.enter: the class is applied while the animation runs, then
      // removed.
      await _rawClick(ui, '#toggle');
      await ui.expectCount('#fading.fade-in', 1);
      await ui.settle();
      await ui.expectCount('#fading', 1);
      await ui.expectCount('#fading.fade-in', 0);
      // animate.leave: the element stays (with the leave class) until its
      // animation finished.
      await _rawClick(ui, '#toggle');
      await ui.expectCount('#fading.fade-out', 1);
      await ui.settle();
      await ui.expectCount('#fading', 0);
      await ui.click('#add-item');
      await ui.click('#add-item');
      await ui.expectCount('#items li', 4);
      await ui.expectText('#items li >> nth=3', 'item 2');
      await _rawClick(ui, '#remove-item');
      await ui.expectCount('#items li.fade-out', 1);
      await ui.settle();
      await ui.expectCount('#items li', 3);
      await ui.expectText('#items li >> nth=0', 'beta');
      // Legacy trigger: open <=> closed; (@openClose.done) also fires for the
      // initial state.
      await ui.click('#open');
      await ui.expectText('#anim-done', 'transitions done: 2');
      await ui.expectText('#open', 'close');
      final height = await ui.eval("() => getComputedStyle(document.querySelector('#panel')).height");
      if (height != '60px') throw FlowFailure('expected the open panel to be 60px high, got $height');
      await ui.snap('open');
      await ui.click('#open');
      await ui.expectText('#anim-done', 'transitions done: 3');
      final closed = await ui.eval("() => getComputedStyle(document.querySelector('#panel')).height");
      if (closed != '20px') throw FlowFailure('expected the closed panel to be 20px high, got $closed');
    }),
    // The server output of the application localized in the source locale
    // and in French: one executable, each locale rendered in its own isolate
    // (its translations, its locale data), `/` redirected by Accept-Language
    // (the browser's is en-US), the pages hydrated.
    Flow('server-i18n', modes: {Mode.serverI18n}, angular: false, (c) async {
      final ui = c.ui;
      await ui.goto('/fr/');
      await ui.expectText('#i18n h2', 'Internationalisation');
      await ui.expectText('#greeting', 'Bonjour Marie, bon retour !');
      await ui.expectText('#cart', 'Votre panier est vide');
      await ui.expectText('#fr-date', 'vendredi 15 mars 2024 · 15/03/2024 13:45');
      if (await ui.eval('() => document.documentElement.lang') != 'fr') throw FlowFailure('expected <html lang="fr">');
      // The client of the locale runs on the server-rendered page.
      await ui.click('#add-cart');
      await ui.expectText('#cart', 'Un article dans votre panier');
      await ui.goto('/');
      if (!RegExp(r'^/en-US/?$').hasMatch(ui.path)) throw FlowFailure('expected the redirect to /en-US/, at ${ui.path}');
      await ui.expectText('#i18n h2', 'Internationalization');
      await ui.expectText('#greeting', 'Hello Marie, welcome back!');
      await ui.expectText('#cart', 'Your cart is empty');
      if (await ui.eval('() => document.documentElement.lang') != 'en-US') throw FlowFailure('expected <html lang="en-US">');
    }),
    Flow('blocks', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectText('#timer-content', 'loaded after a timer');
      await ui.expectText('#when', RegExp(r'^not ready'));
      await ui.click('#ready');
      await ui.expectText('#lazy .lazy', 'lazy panel (3 items)');
      if (!c.isAngular && c.variant!.compiler == Compiler.dart2js && !c.requests().any(isDeferredPartFile)) {
        throw FlowFailure('the @defer block did not load its part file');
      }
      await ui.expectText('#risky', 'all good');
      await ui.click('#break');
      await ui.expectCount('#risky', 0);
      await ui.expectText('#caught', 'caught: Bad state: the component broke');
      await ui.snap('loaded');
    }),
  ],
);
