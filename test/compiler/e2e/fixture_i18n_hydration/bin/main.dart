// Renders each component on the server, hydrates the HTML with a browser-like
// application over the SSR DOM and prints what happened, as one JSON line per
// scenario.
import 'dart:convert';

import 'package:fixture/app.dart';
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/localize.dart';
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/core/hydration/client.dart';
import 'package:ngx_next/src/core/render/dom_adapter.dart';

const shell = '<html><head><title>t</title></head><body><app-root></app-root></body></html>';

List<SNode> nodesUnder(SNode root) {
  final out = <SNode>[];
  void walk(SNode n) {
    out.add(n);
    if (n is SParentNode) n.children.forEach(walk);
  }

  walk(root);
  return out;
}

String describe(SNode n) => n is SElement
    ? '<${n.tagName}>'
    : n is SText
        ? '"${n.data}"'
        : n is SComment
            ? '<!--${n.data}-->'
            : '$n';

String inner(SElement root) =>
    root.outerHtml.replaceFirst(RegExp('^<app-root[^>]*>'), '').replaceFirst(RegExp(r'</app-root>$'), '');

/// The content of [root] without comments and hydration attributes.
String content(SElement root) =>
    inner(root).replaceAll(RegExp('<!--.*?-->'), '').replaceAll(RegExp(' ng[^ =>]*="[^"]*"'), '');

Future<void> run<T extends Object>(String name, ComponentDef<T> def,
    {Map<String, String> translations = const {},
    bool support = true,
    void Function(T component, List<String> states, String Function() state)? update}) async {
  loadTranslations({for (final e in translations.entries) computeMsgId(e.key): e.value});
  final result = <String, Object?>{'name': name};
  try {
    final features = [if (support) withI18nSupport()];
    final html = await renderApplication(def, document: shell, providers: [provideClientHydration(features)]);
    final doc = parseDocument(html);
    final root = doc.querySelector('app-root')!;
    result['annotated'] = root.getAttribute('ngh') != null;
    result['skipped'] = root.getAttribute('ngskiphydration') != null;
    result['serverHtml'] = root.outerHtml;
    result['server'] = content(root);
    final serverNodes = Set<SNode>.identity()..addAll(nodesUnder(root));

    final app = await createApplicationRef(
      renderer: ServerRenderer(doc),
      platformId: 'browser',
      document: doc,
      providers: [
        ValueProvider(DomAdapter, ServerDomAdapter(doc)),
        FactoryProvider(
            TransferState, () => TransferState.fromDocument(inject<DomAdapter>(DomAdapter), inject<String>(APP_ID))),
        provideClientHydration(features),
      ],
    );
    final ref = app.bootstrap(def);
    await app.whenStable();
    await Future<void>.delayed(Duration.zero);
    result['client'] = content(root);
    result['clientHtml'] = inner(root);
    // Empty text nodes are restored: the HTML cannot hold them.
    result['fresh'] = [
      for (final n in nodesUnder(root))
        if (!serverNodes.contains(n) && !(n is SText && n.data.isEmpty)) describe(n),
    ];
    result['skippedComponents'] = (app.renderer.hydration as ClientHydration?)?.componentsSkippedHydration;
    if (update != null) {
      final states = <String>[];
      update(ref.instance, states, () {
        ref.changeDetectorRef.detectChanges();
        return content(root);
      });
      result['states'] = states;
    }
    app.destroy();
  } catch (e, s) {
    result['error'] = '$e\n$s';
  }
  clearTranslations();
  print('RESULT ${jsonEncode(result)}');
}

Future<void> main() async {
  consoleSink = (level, message) {};
  await run('without support', SimpleNgDef, support: false);
  await run('simple', SimpleNgDef);
  await run('embedded view', InEmbeddedViewNgDef);
  await run('ng-container', OnContainerNgDef);
  await run('structural ng-container', OnStructuralContainerNgDef);
  await run('dropped placeholder', DroppedPlaceholderNgDef, translations: {
    r'Some {$START_TAG_STRONG}strong{$CLOSE_TAG_STRONG} content': 'Some normal content',
  });
  await run('projected', ProjectedContentNgDef);
  await run('not projected', NotProjectedNgDef);
  await run('interleaved', InterleavedNgDef);
  await run('disjoint', DisjointNgDef);
  await run('nested projection', NestedProjectionNgDef);
  await run('hosting projected', HostingProjectedNgDef);
  await run('multiple elements', MultipleElementsNgDef);
  await run('disconnected by projection', DisconnectedByProjectionNgDef);
  await run('container anchor', ContainerAnchorNgDef);
  await run('reordered', ReorderedNgDef, translations: {
    r'{$START_TAG_DIV}one{$CLOSE_TAG_DIV}{$START_TAG_SPAN}two{$CLOSE_TAG_SPAN}':
        r'{$START_TAG_SPAN}dos{$CLOSE_TAG_SPAN}{$START_TAG_DIV}uno{$CLOSE_TAG_DIV}',
  });
  await run('additional elements', AdditionalElementsNgDef, translations: {
    '{VAR_PLURAL, plural, other {normal}}': '{VAR_PLURAL, plural, other {<strong>strong</strong>}}',
  });
  await run('removed elements', RemovedElementsNgDef, translations: {
    r'Hello {$START_TAG_STRONG}World{$CLOSE_TAG_STRONG}!': 'Bonjour!',
  });
  await run('different case', DifferentCaseNgDef);
  await run('simple ICUs', SimpleIcusNgDef, update: (c, states, state) {
    c.first = 1;
    c.second = 5;
    states.add(state());
  });
  await run('nested ICUs', NestedIcusNgDef);
  await run('shared data', SharedDataNgDef);
  await run('containers', ContainersNgDef);
  await run('ngFor', WithNgForNgDef);
  await run('@for', WithForNgDef);
  await run('ngSkipHydration', SkippedWithI18nNgDef);
  await run('live', LiveNgDef, update: (c, states, state) {
    c.n = 4;
    states.add(state());
    c.n = 0;
    c.kind = 'b';
    states.add(state());
    c.n = 1;
    c.kind = 'a';
    c.empty = '!';
    states.add(state());
    c.rows = [3, 1];
    states.add(state());
  });
}
