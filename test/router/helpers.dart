// Test harness for router integration tests: hand-written components in the
// shape the ngx compiler emits (views creating `<router-outlet>`, links with
// `RouterLink`/`RouterLinkActive`), rendered with the server renderer.
import 'dart:async';

import 'package:ngx_next/src/common/location/location.dart';
import 'package:ngx_next/src/common/location/platform_location.dart';
import 'package:ngx_next/src/common/location/testing/testing.dart';
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart';
import 'package:ngx_next/src/core/render/dom_adapter.dart';
import 'package:ngx_next/src/core/view/query.dart' show Query;
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_dom_adapter.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:ngx_next/src/router/router_library.dart';

/// Instance of the test components: records what Angular's spec components
/// record (params, lifecycle).
class TCmp implements OnInit, OnChanges, OnDestroy {
  TCmp(this.spec)
      : route = inject<ActivatedRoute?>(ActivatedRoute, optional: true),
        injector = inject<Injector>(Injector) {
    final r = route;
    if (r != null) {
      r.params.listen((p) {
        recordedParams.add(p);
        snapshotParams.add(r.snapshot.params);
      });
      r.url.listen((u) => recordedUrls.add(u.map((s) => s.path).join('/')));
    }
    spec.onCreate?.call(this);
    log.add('${spec.selector}:create');
  }

  final CmpSpec spec;
  final ActivatedRoute? route;
  final Injector injector;
  final List<Params> recordedParams = <Params>[];
  final List<Params> snapshotParams = <Params>[];
  final List<String> recordedUrls = <String>[];
  final List<RouterOutlet> outlets = <RouterOutlet>[];
  final List<RouterLink> links = <RouterLink>[];
  final List<RouterLinkActive> linkActives = <RouterLinkActive>[];
  final Map<String, Object?> inputs = <String, Object?>{};

  /// Global lifecycle log of all test components.
  static final List<String> log = <String>[];

  /// The `ngOnChanges` calls: `name:previous->current(first)` entries.
  final List<List<String>> changes = <List<String>>[];

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    this.changes.add([
      for (final e in changes.entries)
        '${e.key}:${e.value.previousValue}->${e.value.currentValue}${e.value.firstChange ? '(first)' : ''}'
    ]);
  }

  @override
  void ngOnInit() => log.add('${spec.selector}:init');

  @override
  void ngOnDestroy() => log.add('${spec.selector}:destroy');
}

/// A test component template part.
sealed class Part {
  const Part();
}

/// Text computed from the component (re-evaluated on each check; signal
/// reads are tracked).
class Txt extends Part {
  const Txt(this.text);
  final String Function(TCmp c) text;
}

/// `<router-outlet [name]="name">`.
class OutletPart extends Part {
  const OutletPart([this.name]);
  final String? name;
}

/// `<tag routerLink ...>text<children/></tag>`, optionally with
/// `routerLinkActive` (whose content query collects the RouterLinks of
/// [children]). With [routerLink] false the element has no RouterLink.
class LinkPart extends Part {
  const LinkPart(this.text,
      {this.tag = 'a',
      this.attrs = const {},
      this.configure,
      this.activeClasses,
      this.configureActive,
      this.routerLink = true,
      this.children = const []});
  final String text;
  final bool routerLink;
  final List<LinkPart> children;
  final String tag;
  final Map<String, String> attrs;
  final void Function(RouterLink link, TCmp c)? configure;
  final Object? activeClasses;
  final void Function(RouterLinkActive active, TCmp c)? configureActive;
}

/// Specification of a test component.
class CmpSpec {
  CmpSpec(this.selector, this.parts, {this.onCreate, this.inputs = const []});
  final String selector;
  final List<Object> parts;
  final void Function(TCmp c)? onCreate;

  /// Input names (bound by `withComponentInputBinding`).
  final List<String> inputs;
}

/// Creates the definition of a test component rendering [parts] (Strings
/// are static text).
ComponentDef<Object?> cmp(String selector, [List<Object> parts = const [], void Function(TCmp c)? onCreate,
    List<String> inputs = const []]) {
  final spec = CmpSpec(selector, parts, onCreate: onCreate, inputs: inputs);
  return ComponentDef<Object?>(
    type: TCmp,
    selector: selector,
    factory: () => TCmp(spec),
    template: _TView.new,
    inputs: {for (final i in inputs) i: i},
    setInput: (instance, name, value) => (instance! as TCmp).inputs[name] = value,
  );
}

final class _TView extends ComponentView<Object?> {
  _TView(super.ref);

  TCmp get c => ctx! as TCmp;
  final List<void Function()> _updates = <void Function()>[];

  @override
  void createView() {
    final c = this.c;
    for (final part in c.spec.parts) {
      if (part is String) {
        renderer.appendChild(hostElement, renderer.createText(part));
      } else if (part is Txt) {
        final node = renderer.createText('');
        renderer.appendChild(hostElement, node);
        Object? last = unset;
        _updates.add(() {
          final v = part.text(c);
          if (!identical(v, last) && v != last) {
            last = v;
            renderer.setValue(node, v);
          }
        });
      } else if (part is OutletPart) {
        final element = renderer.createElement('router-outlet');
        if (part.name != null) renderer.setAttribute(element, 'name', part.name!);
        renderer.appendChild(hostElement, element);
        final injector = NodeInjector(this.injector, element, renderer: renderer, view: this);
        final outlet = runInInjectionContext(injector, RouterOutlet.new);
        injector.registerDirective(RouterOutlet, outlet);
        final ref = DirectiveRef<RouterOutlet>(outlet, element, this);
        addDirective(ref);
        c.outlets.add(outlet);
        if (part.name != null) {
          outlet.name = part.name!;
          ref.recordChange('name', unset, part.name);
        }
        _updates.add(ref.ngDoCheckHooks);
      } else if (part is LinkPart) {
        _renderLink(part, hostElement, null);
      } else {
        throw ArgumentError('Unknown part $part');
      }
    }
  }

  /// Renders [part] into [parent]; adds its RouterLinks (and those of its
  /// children) to [found].
  void _renderLink(LinkPart part, Object parent, List<RouterLink>? found) {
    final c = this.c;
    final element = renderer.createElement(part.tag);
    part.attrs.forEach((k, v) => renderer.setAttribute(element, k, v));
    renderer.appendChild(element, renderer.createText(part.text));
    renderer.appendChild(parent, element);
    final injector = NodeInjector(this.injector, element, renderer: renderer, view: this)..attributes = part.attrs;
    if (part.routerLink) {
      final link = runInInjectionContext(injector, RouterLink.new);
      injector.registerDirective(RouterLink, link);
      final linkRef = DirectiveRef<RouterLink>(link, element, this);
      addDirective(linkRef);
      c.links.add(link);
      found?.add(link);
      part.configure?.call(link, c);
      linkRef.recordChange('routerLink', unset, true);
      listen(element, 'click', (e) {
        if (!link.handleClick(e)) e.preventDefault();
      });
      String? lastHref;
      String? lastTarget;
      var first = true;
      _updates.add(() {
        linkRef.ngDoCheckHooks();
        final href = link.reactiveHref();
        if (first || href != lastHref) {
          lastHref = href;
          if (href == null) {
            renderer.removeAttribute(element, 'href');
          } else {
            renderer.setAttribute(element, 'href', href);
          }
        }
        final target = link.reactiveTarget();
        if (first || target != lastTarget) {
          lastTarget = target;
          if (target == null) {
            renderer.removeAttribute(element, 'target');
          } else {
            renderer.setAttribute(element, 'target', target);
          }
        }
        first = false;
      });
    }
    RouterLinkActive? active;
    DirectiveRef<RouterLinkActive>? activeRef;
    if (part.activeClasses != null) {
      final a = runInInjectionContext(injector, RouterLinkActive.new);
      active = a;
      injector.registerDirective(RouterLinkActive, a);
      final ref = DirectiveRef<RouterLinkActive>(a, element, this);
      activeRef = ref;
      addDirective(ref);
      c.linkActives.add(a);
      a.routerLinkActive = part.activeClasses;
      part.configureActive?.call(a, c);
      ref.recordChange('routerLinkActive', unset, part.activeClasses);
    }
    final descendants = <RouterLink>[];
    for (final child in part.children) {
      _renderLink(child, element, descendants);
    }
    found?.addAll(descendants);
    if (active != null) {
      final a = active;
      // What the generated code does for `@ContentChildren(RouterLink,
      // descendants: true) links`: `createContentQuery` at creation, and
      // `refreshContentQuery` (`if (q.refresh()) instance.links = q.list;`)
      // before the content hooks.
      final query = Query<RouterLink>((out) => out.addAll(descendants));
      final ref = activeRef!;
      _updates.add(() {
        ref.ngDoCheckHooks();
        if (query.refresh()) a.links = query.list;
      });
    }
  }

  @override
  void updateView() {
    for (final u in _updates) {
      u();
    }
  }
}

/// A bootstrapped test application.
class TestApp {
  TestApp(this.app, this.doc, this.root);

  final ApplicationRef app;
  final SDocument doc;
  final ComponentRef<Object?> root;

  EnvironmentInjector get injector => app.injector;
  Router get router => injector.get<Router>(Router);
  Location get location => injector.get<Location>(Location);

  /// The [SpyLocation] (apps created with `spyLocation: true`).
  SpyLocation get spy => location as SpyLocation;

  /// Simulates a browser location change (Angular's
  /// `simulateLocationChange(url, 'history')`): pushes [url] then fires a
  /// popstate for it.
  void simulateLocationChange(String url) {
    location.go(url);
    location.historyGo(0);
  }
  TCmp get rootCmp => root.instance! as TCmp;

  /// Text content of the root component (Angular's `toHaveText`), with
  /// whitespace collapsed.
  String get text => (doc.querySelector(rootSelector)!.textContent).replaceAll(RegExp(r'\s+'), ' ').trim();

  String get html => doc.querySelector(rootSelector)!.outerHtml.replaceAll('<!---->', '');

  String rootSelector = 'root-cmp';

  /// Lets pending navigations and change detection settle (Angular's
  /// `advance(fixture)`).
  Future<void> advance() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await app.whenStable();
    }
    app.tick();
  }

  /// Navigates by URL and settles.
  Future<bool> navigateByUrl(String url) async {
    final result = router.navigateByUrl(url);
    await advance();
    return result;
  }

  void destroy() => app.destroy();
}

/// Bootstraps [rootDef] (default: `root-cmp` with one primary outlet) with
/// `provideRouter(routes, features)` and location mocks.
Future<TestApp> createTestApp(Routes routes,
    {List<RouterFeature> features = const [],
    List<Object> providers = const [],
    ComponentDef<Object?>? rootDef,
    String initialPath = '',
    bool spyLocation = false,
    bool advance = true}) async {
  final doc = SDocument();
  final def = rootDef ?? cmp('root-cmp', [const OutletPart()]);
  doc.body.appendChild(SElement(def.selector));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'server',
    document: doc,
    providers: [
      provideRouter(routes, features),
      // Angular's TestBed: the real Location over a MockPlatformLocation, or
      // the SpyLocation of `provideLocationMocks()`.
      if (spyLocation)
        ...provideLocationMocks()
      else
        FactoryProvider(PlatformLocation, () => MockPlatformLocation(
            initialPath.isEmpty ? null : MockPlatformLocationConfig(startUrl: 'http://localhost$initialPath'))),
      ValueProvider(DomAdapter, ServerDomAdapter(doc)),
      ...providers,
    ],
  );
  if (spyLocation && initialPath.isNotEmpty) {
    (app.injector.get<Location>(Location) as SpyLocation).setInitialPath(initialPath);
  }
  final ref = app.bootstrap(def);
  final t = TestApp(app, doc, ref)..rootSelector = def.selector;
  if (advance) await t.advance();
  return t;
}

/// Records the router events (Angular's `expectEvents` pairs).
List<String> eventsOf(List<Event> events) => [
      for (final e in events)
        if (e is RouterEvent) '${e.runtimeType} ${e.url}' else '${e.runtimeType}',
    ];

/// The public router events of [router] collected into a list.
List<Event> recordEvents(Router router) {
  final events = <Event>[];
  router.events.listen(events.add);
  return events;
}

/// A future completing after [ms] milliseconds.
Future<void> delay([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

/// Completes [c] (helper for guards resolving later).
FutureOr<T> later<T>(T value, [int ms = 0]) => Future<T>.delayed(Duration(milliseconds: ms), () => value);
