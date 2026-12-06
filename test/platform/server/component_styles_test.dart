// View encapsulation and component styles at the renderer level, over the
// server DOM: ports of the relevant cases of
// angular/packages/platform-browser/test/dom/dom_renderer_spec.ts and
// shadow_dom_spec.ts (the browser platform is emulated with
// `platformId: 'browser'` on a ServerRenderer, which attaches shadow roots
// and serializes them as declarative shadow roots), plus the server platform
// (SSR styles with `ng-app-id`, CSP nonce, shadow DOM rendered as emulated)
// and the client reusing the styles rendered on the server.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/runtime.dart' show ComponentDef, ComponentRef, ComponentView, ViewContainer, ViewContainerRef;
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/core/render/dom_renderer_factory.dart' show addBaseHrefToCssSourceMap;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/html_document.dart';
import 'package:ngx_next/src/platform/server/render.dart' show bootstrapServerApplication, renderApplication;
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

class _Cmp {}

/// A hand-written component view running [build] at creation.
final class _View extends ComponentView<_Cmp> {
  _View(super.ref, this.build);

  final void Function(_View view) build;

  @override
  void createView() => build(this);

  /// Appends `<div class="[cls]">` to [parent] (default: the host).
  SElement div(String cls, [Object? parent]) {
    final d = renderer.createElement('div');
    renderer.setAttribute(d, 'class', cls);
    renderer.appendChild(parent ?? hostElement, d);
    return d as SElement;
  }

  /// Instantiates [def] on a new element appended to [parent].
  ComponentRef<_Cmp> child(ComponentDef<_Cmp> def, [Object? parent]) {
    final el = renderer.createElement(def.selector);
    renderer.appendChild(parent ?? hostElement, el);
    final c = ComponentRef.create(def, renderer: renderer, hostElement: el, parentInjector: injector, parentView: this);
    addComponent(c);
    return c;
  }
}

ComponentDef<_Cmp> cmp(
  String selector, {
  required String id,
  ViewEncapsulation encapsulation = ViewEncapsulation.emulated,
  List<String> styles = const [],
  List<String> externalStyles = const [],
  void Function(_View view)? build,
}) =>
    ComponentDef<_Cmp>(
      type: _Cmp,
      selector: selector,
      factory: _Cmp.new,
      template: (ref) => _View(ref, build ?? (_) {}),
      id: id,
      styles: styles,
      externalStyles: externalStyles,
      encapsulation: encapsulation,
    );

final emulatedDef = cmp('cmp-emulated',
    id: 'cemu', styles: const ['.emulated[_ngcontent-%COMP%] { color: blue; }'], build: (v) => v.div('emulated'));

final noneDef = cmp('cmp-none',
    id: 'cnone',
    encapsulation: ViewEncapsulation.none,
    styles: const ['.none { color: lime; }'],
    build: (v) => v.div('none'));

final shadowDef = cmp('cmp-shadow',
    id: 'cshadow',
    encapsulation: ViewEncapsulation.shadowDom,
    styles: const ['.shadow { color: red; }'],
    build: (v) => v.div('shadow'));

final isolatedDef = cmp('cmp-shadow-children',
    id: 'ciso',
    encapsulation: ViewEncapsulation.experimentalIsolatedShadowDom,
    styles: const ['.shadow { color: red; }'], build: (v) {
  final d = v.div('shadow');
  v
    ..child(emulatedDef, d)
    ..child(noneDef, d);
});

final someAppDef = cmp('app-root', id: 'capp', build: (v) {
  v
    ..child(shadowDef)
    ..child(emulatedDef)
    ..child(noneDef);
});

String innerHtml(SParentNode node) {
  final b = StringBuffer();
  node.writeChildren(b);
  return b.toString();
}

List<String> styleTexts(SParentNode node) => [
      for (final c in node.children)
        if (c is SElement && c.tagName == 'style') c.textContent,
    ];

SDocument newDoc([String head = '']) =>
    parseDocument('<!DOCTYPE html><html><head>$head</head><body><app-root></app-root></body></html>');

Future<ApplicationRef> app(SDocument doc, {String platformId = 'browser', List<Object> providers = const []}) =>
    createApplicationRef(renderer: ServerRenderer(doc), platformId: platformId, document: doc, providers: providers);

SElement host(SDocument doc, String selector) => doc.querySelector(selector)!;

void main() {
  group('encapsulation (browser)', () {
    test('should style non-descendant components correctly with different types of encapsulation', () async {
      final doc = newDoc();
      (await app(doc)).bootstrap(someAppDef);

      final shadowHost = host(doc, 'cmp-shadow');
      final shadowRoot = shadowHost.shadowRoot!;
      expect(shadowRoot.querySelector('.shadow'), isNotNull);
      // Its own styles, then the other styles of the application.
      expect(styleTexts(shadowRoot), [
        '.shadow { color: red; }',
        '.emulated[_ngcontent-ng-cemu] { color: blue; }',
        '.none { color: lime; }',
      ]);
      expect(shadowHost.attributes.keys, isNot(contains(startsWith('_nghost'))));

      expect(innerHtml(host(doc, 'cmp-emulated')), '<div _ngcontent-ng-cemu="" class="emulated"></div>');
      expect(host(doc, 'cmp-emulated').getAttribute('_nghost-ng-cemu'), '');
      expect(innerHtml(host(doc, 'cmp-none')), '<div class="none"></div>');

      expect(styleTexts(doc.head), ['.emulated[_ngcontent-ng-cemu] { color: blue; }', '.none { color: lime; }']);
      // No server marker on the client.
      expect(innerHtml(doc.head), isNot(contains('ng-app-id')));
    });

    test('shadow roots serialize as declarative shadow roots', () async {
      final doc = newDoc();
      (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(shadowDef)));
      expect(
          doc.body.outerHtml,
          '<body><app-root><cmp-shadow><template shadowrootmode="open"><style>.shadow { color: red; }</style>'
          '<div class="shadow"></div></template></cmp-shadow></app-root></body>');
    });

    test('isolated shadow roots only get their own styles', () async {
      final doc = newDoc();
      (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(isolatedDef)));
      final shadowRoot = host(doc, 'cmp-shadow-children').shadowRoot!;
      expect(styleTexts(shadowRoot), ['.shadow { color: red; }']);
      // Children inside the isolated root are emulated as usual, with their
      // styles in the document only.
      expect(innerHtml(shadowRoot), contains('<cmp-emulated _nghost-ng-cemu=""><div _ngcontent-ng-cemu=""'));
      expect(styleTexts(doc.head), ['.emulated[_ngcontent-ng-cemu] { color: blue; }', '.none { color: lime; }']);
    });

    test('content projected into a shadow root moves into it (no slots)', () async {
      final doc = newDoc();
      final projecting = cmp('cmp-projecting', id: 'cproj', encapsulation: ViewEncapsulation.shadowDom, build: (v) {
        final wrap = v.div('wrap');
        v.project(wrap, 0);
      });
      (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) {
        final el = v.renderer.createElement('cmp-projecting');
        v.renderer.appendChild(v.hostElement, el);
        final text = v.renderer.createText('projected');
        final c = ComponentRef.create(projecting,
            renderer: v.renderer,
            hostElement: el,
            parentInjector: v.injector,
            parentView: v,
            projectableNodes: [
              [text]
            ]);
        v.addComponent(c);
      }));
      final el = host(doc, 'cmp-projecting');
      expect(el.children, isEmpty);
      expect(innerHtml(el.shadowRoot!), '<div class="wrap">projected</div>');
    });

    test('ShadowDom renderer maps the shadow root back to the host', () async {
      final doc = newDoc();
      late ComponentRef<_Cmp> ref;
      (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) => ref = v.child(shadowDef)));
      final r = ref.componentRenderer;
      final div = host(doc, 'cmp-shadow').shadowRoot!.querySelector('div')!;
      final shadowRoot = host(doc, 'cmp-shadow').shadowRoot!;
      // As Angular's ShadowDomRenderer: the host maps to its shadow root.
      expect(r.parentNode(div), same(shadowRoot));
      expect(r.parentNode(host(doc, 'cmp-shadow')), isNull);
      final added = r.createElement('span');
      r.appendChild(host(doc, 'cmp-shadow'), added);
      expect((added as SElement).parent, same(host(doc, 'cmp-shadow').shadowRoot));
      r.removeChild(null, added);
      expect(added.parent, isNull);
    });

    test('should not leak styles into previously used shadow roots', () async {
      final doc = newDoc();
      final a = await app(doc);
      final first =
          shadowDef.create(renderer: a.renderer, hostElement: SElement('cmp-shadow'), parentInjector: a.injector);
      final firstRoot = (first.hostElement as SElement).shadowRoot!;
      first.destroy();
      final none = noneDef.create(renderer: a.renderer, hostElement: SElement('cmp-none'), parentInjector: a.injector);
      expect(styleTexts(firstRoot), ['.shadow { color: red; }']);
      none.destroy();
    });

    test('should support bootstrapping under a shadow root', () async {
      final doc = newDoc();
      final container = SElement('div');
      doc.body.appendChild(container);
      final shadowRoot = container.attachShadow();
      final root = SElement('app-root');
      shadowRoot.appendChild(root);
      final a = await app(doc);
      a.bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(emulatedDef)), hostElement: root);
      expect(styleTexts(shadowRoot), ['.emulated[_ngcontent-ng-cemu] { color: blue; }']);
      expect(styleTexts(doc.head), isEmpty);
    });

    test('dynamically created components get no encapsulation attribute of their container', () async {
      final doc = newDoc();
      late ViewContainerRef vcr;
      final parentDef = cmp('app-root', id: 'cparent', styles: const ['p[_ngcontent-%COMP%] {}'], build: (v) {
        final anchor = v.renderer.createComment('');
        v.renderer.appendChild(v.hostElement, anchor);
        final c = ViewContainer(v, anchor);
        v.addContainer(c);
        vcr = ViewContainerRef(c, v.injector);
      });
      (await app(doc)).bootstrap(parentDef);
      vcr.createComponent(emulatedDef);
      final el = host(doc, 'cmp-emulated');
      expect(el.attributes.keys.toList(), ['_nghost-ng-cemu']);
      expect(styleTexts(doc.head), ['p[_ngcontent-ng-cparent] {}', '.emulated[_ngcontent-ng-cemu] { color: blue; }']);
    });

    test('external styles are linked with the encapsulation id', () async {
      final doc = newDoc();
      final def = cmp('cmp-ext', id: 'cext', externalStyles: const ['packages/fixture/ext.css']);
      final shadow = cmp('cmp-ext-shadow',
          id: 'cexts', encapsulation: ViewEncapsulation.shadowDom, externalStyles: const ['s.css']);
      (await app(doc, providers: [const ValueProvider(CSP_NONCE, 'n1')])).bootstrap(cmp('app-root',
          id: 'capp',
          build: (v) => v
            ..child(def)
            ..child(shadow)));
      expect(innerHtml(doc.head),
          '<link rel="stylesheet" href="packages/fixture/ext.css?ngcomp=ng-cext&amp;e=0" nonce="n1">');
      expect(host(doc, 'cmp-ext').getAttribute('_nghost-ng-cext'), '');
      expect(
          innerHtml(host(doc, 'cmp-ext-shadow').shadowRoot!),
          '<link rel="stylesheet" href="packages/fixture/ext.css?ngcomp=ng-cext&amp;e=0" nonce="n1">'
          '<link rel="stylesheet" href="s.css?ngcomp&amp;e=3" nonce="n1">');
    });

    test('applies the CSP nonce to the styles of shadow roots', () async {
      final doc = newDoc();
      (await app(doc, providers: [const ValueProvider(CSP_NONCE, 'n0nce')]))
          .bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(shadowDef)));
      expect(innerHtml(host(doc, 'cmp-shadow').shadowRoot!), startsWith('<style nonce="n0nce">.shadow'));
    });

    test('a custom APP_ID scopes the attributes', () async {
      final doc = newDoc();
      (await app(doc, providers: [const ValueProvider(APP_ID, 'my-app')]))
          .bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(emulatedDef)));
      expect(innerHtml(host(doc, 'cmp-emulated')), '<div _ngcontent-my-app-cemu="" class="emulated"></div>');
      expect(styleTexts(doc.head), ['.emulated[_ngcontent-my-app-cemu] { color: blue; }']);
    });

    test('injecting Renderer in a component gives its view renderer', () async {
      final doc = newDoc();
      late ComponentRef<_Cmp> ref;
      (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) => ref = v.child(emulatedDef)));
      final r = ref.injector.get<Renderer>(Renderer);
      expect(r, same(ref.componentRenderer));
      expect((r.createElement('i') as SElement).attributes, {'_ngcontent-ng-cemu': ''});
    });
  });

  group('REMOVE_STYLES_ON_COMPONENT_DESTROY', () {
    Future<void> check(ComponentDef<_Cmp> def, String style, {required bool remove}) async {
      final doc = newDoc();
      final a =
          await app(doc, providers: [if (!remove) const ValueProvider(REMOVE_STYLES_ON_COMPONENT_DESTROY, false)]);
      ComponentRef<_Cmp> create() =>
          def.create(renderer: a.renderer, hostElement: SElement(def.selector), parentInjector: a.injector);
      final one = create();
      final two = create();
      int count() => styleTexts(doc.head).where((s) => s.contains(style)).length;
      expect(count(), 1);
      // Remove a single instance of the component.
      one.destroy();
      expect(count(), 1);
      // Remove all instances.
      two.destroy();
      expect(count(), remove ? 0 : 1);
      // Rendering it again adds the styles once.
      final three = create();
      expect(count(), 1);
      three.destroy();
    }

    test('styles of destroyed components are removed by default (emulated)',
        () => check(emulatedDef, '.emulated', remove: true));
    test('styles of destroyed components are removed by default (none)', () => check(noneDef, '.none', remove: true));
    test('styles are kept when the token is false (emulated)', () => check(emulatedDef, '.emulated', remove: false));
    test('styles are kept when the token is false (none)', () => check(noneDef, '.none', remove: false));

    test('destroying the application removes its styles', () async {
      final doc = newDoc();
      final a = await app(doc, providers: [const ValueProvider(REMOVE_STYLES_ON_COMPONENT_DESTROY, false)]);
      a.bootstrap(someAppDef);
      expect(styleTexts(doc.head), hasLength(2));
      a.destroy();
      expect(styleTexts(doc.head), isEmpty);
    });
  });

  group('server', () {
    test('renders shadow DOM components with emulated encapsulation and marks styles with ng-app-id', () async {
      final doc = newDoc();
      final a = await bootstrapServerApplication(doc);
      a.bootstrap(someAppDef);
      expect(innerHtml(host(doc, 'cmp-shadow')), '<div _ngcontent-ng-cshadow="" class="shadow"></div>');
      expect(host(doc, 'cmp-shadow').getAttribute('_nghost-ng-cshadow'), '');
      expect(host(doc, 'cmp-shadow').shadowRoot, isNull);
      expect(
          innerHtml(doc.head),
          '<style ng-app-id="ng">.shadow { color: red; }</style>'
          '<style ng-app-id="ng">.emulated[_ngcontent-ng-cemu] { color: blue; }</style>'
          '<style ng-app-id="ng">.none { color: lime; }</style>');
    });

    test('renderApplication applies the CSP nonce of the root element', () async {
      final html = await renderApplication(cmp('app-root', id: 'capp', build: (v) => v.child(emulatedDef)),
          document: '<!DOCTYPE html><html><head></head><body><app-root ngCspNonce="r4nd0m"></app-root></body></html>');
      expect(html,
          contains('<style nonce="r4nd0m" ng-app-id="ng">.emulated[_ngcontent-ng-cemu] { color: blue; }</style>'));
    });

    test('the client reuses the styles rendered on the server', () async {
      final html = await renderApplication(someAppDef,
          document: '<!DOCTYPE html><html><head></head><body><app-root></app-root></body></html>');
      final doc = parseDocument(html);
      expect(doc.head.querySelectorAll('style'), hasLength(3));
      final a = await app(doc);
      a.bootstrap(someAppDef);
      // Reused (marked in dev mode), not duplicated, no server marker left.
      expect(innerHtml(doc.head), isNot(contains('ng-app-id')));
      final styles = doc.head.querySelectorAll('style');
      expect([
        for (final s in styles) s.textContent
      ], [
        '.shadow { color: red; }',
        '.emulated[_ngcontent-ng-cemu] { color: blue; }',
        '.none { color: lime; }',
      ]);
      // The server-only shadow style is not used on the client (the shadow
      // root has its own); the others are reused.
      expect([for (final s in styles) s.getAttribute('ng-style-reused')], [null, '', '']);
      // Destroying the client app removes the styles it adopted.
      a.destroy();
      expect(doc.head.querySelectorAll('style'), isEmpty);
    });

    test('styles of another application are not reused', () async {
      final html = await renderApplication(someAppDef,
          document: '<!DOCTYPE html><html><head></head><body><app-root></app-root></body></html>',
          providers: [const ValueProvider(APP_ID, 'other')]);
      final doc = parseDocument(html);
      (await app(doc)).bootstrap(someAppDef);
      expect(doc.head.querySelectorAll('style'), hasLength(5));
    });
  });

  group('CSS namespacing', () {
    const nsStyle = '[_nghost-%COMP%] { color: var(--%NS%foo); }';

    Future<(SDocument, ComponentRef<_Cmp>)> render(ViewEncapsulation encapsulation, List<Object> providers) async {
      final doc = newDoc();
      late ComponentRef<_Cmp> ref;
      final def = cmp('cmp-ns', id: 'cns', encapsulation: encapsulation, styles: const [nsStyle]);
      (await app(doc, providers: providers)).bootstrap(cmp('app-root', id: 'capp', build: (v) => ref = v.child(def)));
      return (doc, ref);
    }

    for (final (label, providers, expected) in [
      ('with provided namespace', [provideCssVarNamespacing('my-namespace')], 'var(--my-namespace_foo)'),
      ('with default (empty) namespace', const <Object>[], 'var(--foo)'),
    ]) {
      group(label, () {
        test('should replace `%NS%` in styles for `Emulated` encapsulation', () async {
          final (doc, _) = await render(ViewEncapsulation.emulated, providers);
          expect(styleTexts(doc.head).where((s) => s.contains(expected)), hasLength(1));
        });

        test('should replace `%NS%` in styles for `None` encapsulation', () async {
          final (doc, _) = await render(ViewEncapsulation.none, providers);
          expect(styleTexts(doc.head).where((s) => s.contains(expected)), hasLength(1));
        });

        test('should replace `%NS%` in styles for `ShadowDom` encapsulation', () async {
          final (doc, _) = await render(ViewEncapsulation.shadowDom, providers);
          expect(styleTexts(host(doc, 'cmp-ns').shadowRoot!).join('\n\n'), contains(expected));
        });
      });
    }

    test('provideCssVarNamespacing defaults to the APP_ID', () async {
      final (doc, _) = await render(ViewEncapsulation.none, [provideCssVarNamespacing()]);
      expect(styleTexts(doc.head).single, contains('var(--ng_foo)'));
    });

    test('should namespace styles set via Renderer.setStyle/removeStyle', () async {
      final (_, ref) = await render(ViewEncapsulation.none, [provideCssVarNamespacing('my-namespace')]);
      final renderer = ref.injector.get<Renderer>(Renderer);
      final div = SElement('div');
      renderer.setStyle(div, '--%NS%foo', 'blue', RendererStyleFlags.dashCase);
      renderer.setStyle(div, '--bar', 'red', RendererStyleFlags.dashCase);
      expect(div.getAttribute('style'), '--my-namespace_foo: blue; --bar: red;');
      renderer.removeStyle(div, '--%NS%foo', RendererStyleFlags.dashCase);
      expect(div.getAttribute('style'), '--bar: red;');
    });

    group('CssVarNamespacer', () {
      Future<CssVarNamespacer> namespacer(List<Object> providers) async =>
          (await app(newDoc(), providers: providers)).injector.get<CssVarNamespacer>(CssVarNamespacer);

      test('should namespace variables when `CSS_VAR_NAMESPACE` is provided', () async {
        final ns = await namespacer([const ValueProvider(CSS_VAR_NAMESPACE, 'my-namespace_')]);
        expect(ns.namespace('--foo'), '--my-namespace_foo');
      });

      test('should fallback to `APP_ID` with an underscore when no namespace is given to provideCssVarNamespacing',
          () async {
        final ns = await namespacer([provideCssVarNamespacing(), const ValueProvider(APP_ID, 'my-app')]);
        expect(ns.namespace('--foo'), '--my-app_foo');
      });

      test('should not namespace variables when `CSS_VAR_NAMESPACE` is not provided', () async {
        expect((await namespacer(const [])).namespace('--foo'), '--foo');
      });

      test('throws an error when a variable is passed in without the leading `--`', () async {
        final ns = await namespacer([const ValueProvider(CSS_VAR_NAMESPACE, 'my-namespace_')]);
        expect(() => ns.namespace('foo'), throwsArgumentError);
      });
    });
  });

  test('should update an external sourceMappingURL by prepending the baseHref as a prefix', () async {
    final doc = newDoc('<base href="/base/">');
    final def = cmp('cmp-none',
        id: 'cnonemap',
        encapsulation: ViewEncapsulation.none,
        styles: const ['.none { color: lime; }\n/*# sourceMappingURL=cmp-none.css.map */']);
    (await app(doc)).bootstrap(cmp('app-root', id: 'capp', build: (v) => v.child(def)));
    expect(styleTexts(doc.head).single, contains('/*# sourceMappingURL=/base/cmp-none.css.map */'));
  });

  group('addBaseHrefToCssSourceMap', () {
    test('should return the original styles if baseHref is empty', () {
      final styles = ['body { color: red; }'];
      expect(addBaseHrefToCssSourceMap('', styles), styles);
    });

    test('should skip styles that do not contain a sourceMappingURL', () {
      final styles = ['body { color: red; }', 'h1 { font-size: 2rem; }'];
      expect(addBaseHrefToCssSourceMap('/base/', styles), styles);
    });

    test('should not modify inline (encoded) sourceMappingURL maps', () {
      final styles = ['/*# sourceMappingURL=data:application/json;base64,xyz */'];
      expect(addBaseHrefToCssSourceMap('/base/', styles), styles);
    });

    test('should prepend baseHref to external sourceMappingURL', () {
      expect(addBaseHrefToCssSourceMap('/base/', ['/*# sourceMappingURL=style.css */']),
          ['/*# sourceMappingURL=/base/style.css */']);
    });

    test('should handle baseHref without a trailing slash correctly', () {
      expect(addBaseHrefToCssSourceMap('/base', ['/*# sourceMappingURL=style.css */']),
          ['/*# sourceMappingURL=/style.css */']);
    });

    test('should not duplicate slashes in the final URL', () {
      expect(addBaseHrefToCssSourceMap('/base/', ['/*# sourceMappingURL=./style.css */']),
          ['/*# sourceMappingURL=/base/style.css */']);
    });

    test('should not add base href to sourceMappingURL that is absolute', () {
      expect(addBaseHrefToCssSourceMap('/base/', ['/*# sourceMappingURL=http://example.com/style.css */']),
          ['/*# sourceMappingURL=http://example.com/style.css */']);
    });

    test('should process multiple styles and handle each case correctly', () {
      expect(
          addBaseHrefToCssSourceMap('/base/', [
            '/*# sourceMappingURL=style1.css */',
            '/*# sourceMappingURL=data:application/json;base64,xyz */',
            'h1 { font-size: 2rem; }',
            '/*# sourceMappingURL=style2.css */',
          ]),
          [
            '/*# sourceMappingURL=/base/style1.css */',
            '/*# sourceMappingURL=data:application/json;base64,xyz */',
            'h1 { font-size: 2rem; }',
            '/*# sourceMappingURL=/base/style2.css */',
          ]);
    });
  });
}
