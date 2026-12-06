// Renders the fixture apps on the server, then hydrates the server HTML with
// a browser-like application over the SSR DOM, printing checks.
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/core/hydration/client.dart';
import 'package:ngx_next/src/core/hydration/incremental.dart' show triggerHydrationFromBlockName;
import 'package:ngx_next/src/core/render/dom_adapter.dart';

const shell = '<html><head><title>t</title></head><body><app-root></app-root><defer-root></defer-root></body></html>';

final Expando<bool> _serverNode = Expando();
final logs = <String>[];

void check(String name, bool ok, [String detail = '']) => print('CHECK $name: ${ok ? 'ok' : 'FAIL $detail'}');

/// Every node under [root], in document order.
List<SNode> nodesUnder(SNode root) {
  final out = <SNode>[];
  void walk(SNode n) {
    out.add(n);
    if (n is SParentNode) {
      for (final c in n.children) {
        walk(c);
      }
    }
  }

  walk(root);
  return out;
}

SElement byId(SDocument doc, String id) => doc.querySelector('#$id')!;

List<SElement> lis(SDocument doc) => byId(doc, 'for').children.whereType<SElement>().toList();

String texts(SDocument doc) => byId(doc, 'for').children.whereType<SElement>().map((e) => e.textContent).join(',');

Future<ApplicationRef> browserApp(SDocument doc, {bool sameContent = true, List<Object> providers = const []}) =>
    createApplicationRef(
      renderer: ServerRenderer(doc),
      platformId: 'browser',
      document: doc,
      providers: [
        ValueProvider(DomAdapter, ServerDomAdapter(doc)),
        FactoryProvider(TransferState, () => TransferState.fromDocument(inject<DomAdapter>(DomAdapter), inject<String>(APP_ID))),
        ValueProvider(serverContent, sameContent),
        ...providers,
      ],
    );

/// Records the errors caught by boundaries instead of printing them.
class QuietErrorHandler extends ErrorHandler {
  final errors = <Object>[];

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

String describe(SNode n) => n is SElement ? '<${n.tagName}${n.getAttribute('id') == null ? '' : '#${n.getAttribute('id')}'}>' : n is SText ? '"${n.data}"' : n is SComment ? '<!--${n.data}-->' : '$n';

Future<void> main() async {
  consoleSink = (level, message) => logs.add('$level: $message');

  // ---------------------------------------------------------------------
  // Full app hydration.
  final html = await renderApplication(AppNgDef,
      document: shell, providers: [provideClientHydration(), ValueProvider(serverContent, true)]);
  print('=== SERVER');
  print(html);

  final doc = parseDocument(html);
  final root = doc.querySelector('app-root')!;
  for (final n in nodesUnder(root)) {
    _serverNode[n] = true;
  }
  final serverTitle = byId(doc, 'title');
  final serverIfTrue = byId(doc, 'if-true');
  final serverChildB = doc.querySelector('b.child')!;
  final serverProjected = byId(doc, 'projected');
  final serverSkipSpan = doc.querySelector('span.skip')!;
  final serverI18n = doc.querySelector('p.i18n')!;
  final serverDyn = doc.querySelector('em.dyn')!;
  final serverTpl = byId(doc, 'tpl');
  final serverShown = byId(doc, 'shown');
  final serverLis = lis(doc);

  final app = await browserApp(doc, providers: [provideClientHydration()]);
  final ref = app.bootstrap(AppNgDef);
  await app.whenStable();
  await Future<void>.delayed(Duration.zero);
  print('=== CLIENT');
  print(doc.body.outerHtml);

  final hydration = app.renderer.hydration as ClientHydration;
  final fresh = [
    for (final n in nodesUnder(root))
      if (_serverNode[n] != true) n,
  ];
  check('same title node', identical(byId(doc, 'title'), serverTitle));
  check('same if node', identical(byId(doc, 'if-true'), serverIfTrue));
  check('same child node', identical(doc.querySelector('b.child'), serverChildB));
  check('same projected node', identical(byId(doc, 'projected'), serverProjected));
  check('same dynamic component node', identical(doc.querySelector('em.dyn'), serverDyn));
  check('same template outlet node', identical(byId(doc, 'tpl'), serverTpl));
  check('same structural directive node', identical(byId(doc, 'shown'), serverShown));
  check('same for nodes', serverLis.length == 3 && [for (var i = 0; i < 3; i++) identical(lis(doc)[i], serverLis[i])].every((b) => b));
  check('skip component re-rendered', !identical(doc.querySelector('span.skip'), serverSkipSpan) && doc.querySelectorAll('span.skip').length == 1);
  check('i18n component re-rendered',
      !identical(doc.querySelector('p.i18n'), serverI18n) && doc.querySelectorAll('p.i18n').length == 1 &&
          doc.querySelector('p.i18n')!.textContent == 'Hi ngx!',
      doc.querySelector('i18n-cmp')!.outerHtml);
  // Only the skipped components and restored empty text nodes are new.
  bool inSkippedHost(SNode n) {
    for (SNode? p = n.parent; p != null; p = p.parent) {
      if (p is SElement && (p.tagName == 'skip-cmp' || p.tagName == 'i18n-cmp')) return true;
    }
    return false;
  }

  final unexpected = [
    for (final n in fresh)
      if (!(n is SText && n.data.isEmpty) && !inSkippedHost(n)) describe(n),
  ];
  check('no new nodes', unexpected.isEmpty, unexpected.join(', '));
  check('no ngh attribute left', !doc.body.outerHtml.contains(' ngh='));
  check('no text markers left', !doc.body.outerHtml.contains('ngtns') && !doc.body.outerHtml.contains('ngetn'));
  check('texts', byId(doc, 'texts').children.map(describe).join(',') == '"","A",<!---->,"x","y",<!---->,"B"',
      byId(doc, 'texts').children.map(describe).join(','));
  check('dropped content not in DOM', doc.querySelector('#dropped') == null);
  check('no dehydrated views left', hydration.containersWithDehydratedViews.isEmpty);
  check('stats', hydration.hydratedComponents >= 5 && hydration.componentsSkippedHydration == 2,
      '${hydration.hydratedComponents} ${hydration.componentsSkippedHydration}');

  // Updates after hydration.
  ref.instance.items.set(['one', 'three', 'four']);
  ref.instance.flag.set(false);
  ref.instance.name = 'x';
  ref.changeDetectorRef.markForCheck();
  await app.whenStable();
  check('updates after hydration', texts(doc) == 'one,three,four' &&
      byId(doc, 'if').textContent == 'no' && byId(doc, 'title').textContent == 'Hello x!' &&
      doc.querySelector('#shown') == null && doc.querySelector('#proj-if') == null,
      doc.body.outerHtml);
  check('for rows kept', identical(lis(doc).first, serverLis.first) && identical(lis(doc)[1], serverLis[2]));
  app.destroy();

  // ---------------------------------------------------------------------
  // Client content differs from the server's: the server-rendered views
  // are replaced.
  final doc2 = parseDocument(html);
  final app2 = await browserApp(doc2, sameContent: false, providers: [provideClientHydration()]);
  app2.bootstrap(AppNgDef);
  await app2.whenStable();
  await Future<void>.delayed(Duration.zero);
  print('=== MISMATCH');
  print(doc2.body.outerHtml);
  check('mismatch if', byId(doc2, 'if').outerHtml.contains('if-false') && doc2.querySelector('#if-true') == null);
  check('mismatch for', texts(doc2) == 'x');
  check('mismatch switch', byId(doc2, 'switch').textContent == 'B');
  check('mismatch projected if removed', doc2.querySelector('#proj-if') == null);
  app2.destroy();

  // ---------------------------------------------------------------------
  // Incremental hydration.
  final html3 = await renderApplication(DeferRootNgDef,
      document: shell.replaceAll('<app-root></app-root>', ''), providers: [provideClientHydration()]);
  print('=== DEFER SERVER');
  print(html3);
  final doc3 = parseDocument(html3);
  final serverIncr = byId(doc3, 'incr-main');
  final serverWhen = byId(doc3, 'when-main');
  final serverNever = byId(doc3, 'never-main');
  // The server loaded the deferred library of the block before rendering it.
  final serverLazy = byId(doc3, 'lazy-main');
  final serverLazySpan = serverLazy.children.whereType<SElement>().first;
  final lazyBlock = serverLazy.getAttribute('ngb')!;
  check('deferred dependencies rendered by the server', serverLazy.textContent == 'panel 0', serverLazy.outerHtml);
  final app3 = await browserApp(doc3, providers: [provideClientHydration()]);
  final ref3 = app3.bootstrap(DeferRootNgDef);
  await app3.whenStable();
  await Future<void>.delayed(Duration.zero);
  print('=== DEFER CLIENT');
  print(doc3.body.outerHtml);
  check('dehydrated blocks kept', identical(byId(doc3, 'incr-main'), serverIncr) &&
      identical(byId(doc3, 'when-main'), serverWhen) && identical(byId(doc3, 'never-main'), serverNever));
  check('no placeholder rendered', !byId(doc3, 'incr').outerHtml.contains('ph'));
  check('regular defer loads', byId(doc3, 'regular').children.whereType<SElement>().map((e) => e.outerHtml).join() == '<p>loaded</p>');
  ref3.instance.ready.set(true);
  ref3.changeDetectorRef.markForCheck();
  await app3.whenStable();
  await Future<void>.delayed(const Duration(milliseconds: 10));
  await app3.whenStable();
  print('=== DEFER WHEN');
  print(doc3.body.outerHtml);
  check('hydrate when keeps node', identical(byId(doc3, 'when-main'), serverWhen) &&
      byId(doc3, 'incr-when').children.whereType<SElement>().length == 1);
  await triggerHydrationFromBlockName(app3.injector, 'd0');
  await app3.whenStable();
  await Future<void>.delayed(const Duration(milliseconds: 10));
  print('=== DEFER INTERACTION');
  print(doc3.body.outerHtml);
  check('hydrate on interaction keeps node', identical(byId(doc3, 'incr-main'), serverIncr) &&
      byId(doc3, 'incr').children.whereType<SElement>().length == 1 && byId(doc3, 'incr-main').getAttribute('jsaction') == null);
  check('hydrate never kept', identical(byId(doc3, 'never-main'), serverNever));
  check('deferred dependencies wait for the hydrate trigger', identical(byId(doc3, 'lazy-main'), serverLazy) &&
      serverLazy.getAttribute('jsaction') != null);
  await triggerHydrationFromBlockName(app3.injector, lazyBlock);
  await app3.whenStable();
  await Future<void>.delayed(const Duration(milliseconds: 10));
  print('=== DEFER LAZY');
  print(doc3.body.outerHtml);
  check('deferred dependencies loaded before hydrating', identical(byId(doc3, 'lazy-main'), serverLazy) &&
      identical(serverLazy.children.whereType<SElement>().first, serverLazySpan) &&
      byId(doc3, 'incr-lazy').children.whereType<SElement>().length == 1 && serverLazy.getAttribute('jsaction') == null,
      byId(doc3, 'incr-lazy').outerHtml);
  ref3.instance.hits = 5;
  ref3.changeDetectorRef.markForCheck();
  await app3.whenStable();
  check('hydrated block is live', identical(byId(doc3, 'incr-main'), serverIncr) && serverIncr.textContent == 'main 5',
      serverIncr.outerHtml);
  check('hydrated deferred component is live', identical(byId(doc3, 'lazy-main'), serverLazy) &&
      serverLazySpan.textContent == 'panel 5', serverLazy.outerHtml);
  app3.destroy();

  // ---------------------------------------------------------------------
  // Event replay script with a CSP nonce.
  final html4 = await renderApplication(AppNgDef,
      document: shell,
      providers: [provideClientHydration(), ValueProvider(serverContent, true), const ValueProvider(CSP_NONCE, 'n0nce')]);
  print('=== NONCE');
  print(html4);

  // Without incremental hydration, hydrate triggers are ignored.
  final html5 = await renderApplication(DeferRootNgDef,
      document: shell.replaceAll('<app-root></app-root>', ''),
      providers: [provideClientHydration([withNoIncrementalHydration()])]);
  print('=== NO INCREMENTAL');
  print(html5);
  final doc5 = parseDocument(html5);
  final serverPlaceholder = byId(doc5, 'incr').children.whereType<SElement>().first;
  final app5 = await browserApp(doc5, providers: [provideClientHydration([withNoIncrementalHydration()])]);
  app5.bootstrap(DeferRootNgDef);
  await app5.whenStable();
  check('placeholder hydrated', identical(byId(doc5, 'incr').children.whereType<SElement>().first, serverPlaceholder));
  app5.destroy();

  // The server did not annotate: the browser renders from scratch.
  final html6 = await renderApplication(AppNgDef, document: shell, providers: [ValueProvider(serverContent, true)]);
  check('no annotation without hydration', !html6.contains('ngh=') && !html6.contains('nghm'));
  final doc6 = parseDocument(html6);
  final serverTitle6 = byId(doc6, 'title');
  logs.clear();
  final app6 = await browserApp(doc6, providers: [provideClientHydration()]);
  app6.bootstrap(AppNgDef);
  await app6.whenStable();
  check('renders from scratch', !identical(byId(doc6, 'title'), serverTitle6) &&
      doc6.querySelectorAll('#title').length == 1 && lis(doc6).length == 3);
  check('NG0505 warning', logs.any((l) => l.contains('NG0505')), logs.join('|'));
  app6.destroy();
  // ---------------------------------------------------------------------
  // @boundary: the server renders the main content or the @error block,
  // the client hydrates it and keeps routing errors to the boundary.
  final html7 = await renderApplication(BoundaryRootNgDef,
      document: shell.replaceAll('<app-root></app-root><defer-root></defer-root>', '<boundary-root></boundary-root>'),
      providers: [provideClientHydration(), ValueProvider(ErrorHandler, QuietErrorHandler())]);
  print('=== BOUNDARY SERVER');
  print(html7);
  final doc7 = parseDocument(html7);
  final serverBndMain = byId(doc7, 'bnd-main');
  final serverBndAfter = byId(doc7, 'bnd-after');
  final errorHandler7 = QuietErrorHandler();
  final app7 = await browserApp(doc7, providers: [provideClientHydration(), ValueProvider(ErrorHandler, errorHandler7)]);
  final ref7 = app7.bootstrap(BoundaryRootNgDef);
  await app7.whenStable();
  await Future<void>.delayed(Duration.zero);
  print('=== BOUNDARY CLIENT');
  print(doc7.body.outerHtml);
  final hydration7 = app7.renderer.hydration as ClientHydration;
  check('boundary main content hydrated', identical(byId(doc7, 'bnd-main'), serverBndMain) &&
      identical(byId(doc7, 'bnd-after'), serverBndAfter));
  check('boundary fallback rendered once', doc7.querySelectorAll('#bnd-fallback').length == 1 &&
      byId(doc7, 'bnd-fail').textContent == 'fallback Bad state: always',
      byId(doc7, 'bnd-fail').outerHtml);
  check('boundary no dehydrated views left', hydration7.containersWithDehydratedViews.isEmpty);
  check('boundary client error reported', errorHandler7.errors.map((e) => '$e').join('|') == 'Bad state: always',
      errorHandler7.errors.join('|'));
  ref7.instance.broken.set(true);
  await app7.whenStable();
  check('boundary catches errors after hydration', doc7.querySelector('#bnd-main') == null &&
      byId(doc7, 'bnd-ok').textContent == 'late Bad state: broken',
      byId(doc7, 'bnd-ok').outerHtml);
  app7.destroy();

  print('=== LOGS');
  logs.forEach(print);
}
