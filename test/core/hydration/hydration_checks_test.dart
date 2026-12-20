// The development checks of `provideClientHydration()` (hydration/api.ts and
// platform-browser/src/hydration.ts), and the enter animations of hydrated
// elements.
@TestOn('vm')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/src/core/animation/platform.dart';
import 'package:ngx_next/src/core/animation/testing.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/core/debug/debug.dart' show DebugHydrationStatus, debugContextOf;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'hydration_checks_test.ngx.dart';

@Component(selector: 'app-root', template: '<p>content</p>')
class App {}

@Component(
  selector: 'app-root',
  template: '<p id="server" animate.enter="fade" (animate.enter)="entered.add(\'server\')">a</p>'
      '@if (late()) {<p id="late" animate.enter="fade" (animate.enter)="entered.add(\'late\')">b</p>}',
)
class Animated {
  final late = signal(false);
  final entered = <String>[];
}

const shell = '<html><head></head><body><app-root></app-root></body></html>';

void main() {
  final logs = <String>[];
  final previous = consoleSink;
  setUp(() {
    logs.clear();
    consoleSink = (level, message) => logs.add('$level: $message');
  });
  tearDown(() {
    TestBed.resetTestingModule();
    consoleSink = previous;
  });

  /// A browser-like application over [html].
  Future<ApplicationRef> browserApp(String html, [List<Object> providers = const []]) {
    final doc = parseDocument(html);
    return createApplicationRef(
      renderer: ServerRenderer(doc),
      platformId: 'browser',
      document: doc,
      providers: [
        ValueProvider(DomAdapter, ServerDomAdapter(doc)),
        FactoryProvider(
            TransferState, () => TransferState.fromDocument(inject<DomAdapter>(DomAdapter), inject<String>(APP_ID))),
        provideClientHydration(),
        ...providers,
      ],
    );
  }

  test('the enter animations of hydrated elements do not run', () async {
    final html = await renderApplication(AnimatedNgDef, document: shell, providers: [provideClientHydration()]);
    expect(html, contains('<p id="server">a</p>'));
    final platform = MockNativeAnimationPlatform()
      ..classAnimations['fade'] = const ElementAnimationTiming(duration: 300, animationName: 'fade');
    final app = await browserApp(html, [ValueProvider(NativeAnimationPlatform, platform)]);
    final ref = app.bootstrap(AnimatedNgDef);
    await app.whenStable();
    platform.flushAnimationFrames();
    SElement byId(String id) => (ref.hostElement as SElement).querySelector('#$id')!;
    expect(ref.instance.entered, isEmpty);
    expect(byId('server').getAttribute('class'), isNull);

    // Elements created later do.
    ref.instance.late.set(true);
    await app.whenStable();
    platform.flushAnimationFrames();
    expect(ref.instance.entered, ['late']);
    expect(byId('late').getAttribute('class'), 'fade');
    app.destroy();
  });

  test('the debug utilities tell what hydration did with the elements', () async {
    final html = await renderApplication(AnimatedNgDef, document: shell, providers: [provideClientHydration()]);
    Future<(ApplicationRef, SElement)> bootstrap(String html) async {
      final app = await browserApp(html);
      final ref = app.bootstrap(AnimatedNgDef);
      await app.whenStable();
      return (app, ref.hostElement as SElement);
    }

    DebugHydrationStatus? statusOf(Object node) => debugContextOf(node)?.hydration?.status;

    final (app, host) = await bootstrap(html);
    expect(statusOf(host.querySelector('#server')!), DebugHydrationStatus.hydrated);
    (app.components.single.instance as Animated).late.set(true);
    await app.whenStable();
    expect(statusOf(host.querySelector('#late')!), isNull);
    app.destroy();

    final (skipped, skippedHost) = await bootstrap(html.replaceFirst('<app-root', '<app-root ngskiphydration="true"'));
    expect(statusOf(skippedHost), DebugHydrationStatus.skipped);
    expect(statusOf(skippedHost.querySelector('#server')!), isNull);
    skipped.destroy();
  });

  test('blocking initial navigation conflicts with hydration', () {
    TestBed.configureTestingModule(providers: [
      provideRouter([], [withEnabledBlockingInitialNavigation()]),
      provideClientHydration(),
    ]);
    TestBed.inject<ApplicationRef>(ApplicationRef);
    expect(logs.where((l) => l.contains('NG05001')).single,
        contains('found both hydration and enabledBlocking initial navigation'));
  });

  test('other initial navigations do not', () {
    TestBed.configureTestingModule(providers: [provideRouter([]), provideClientHydration()]);
    TestBed.inject<ApplicationRef>(ApplicationRef);
    expect(logs.where((l) => l.contains('NG05001')), isEmpty);
  });

  test('missing hydration data is reported, unless the page is rendered by the browser only', () async {
    final app = await browserApp(shell);
    expect(logs.where((l) => l.contains('NG0505')), hasLength(1));
    app.destroy();
    logs.clear();

    final clientApp = await browserApp(shell.replaceFirst('<body>', '<body ngcm>'));
    expect(logs, isEmpty);
    clientApp.destroy();
  });

  group('an application that does not stabilize', () {
    late String html;
    setUp(() async {
      html = await renderApplication(AppNgDef, document: shell, providers: [provideClientHydration()]);
      logs.clear();
    });

    ApplicationRef bootstrap() {
      late ApplicationRef app;
      browserApp(html).then((ref) => app = ref);
      flushMicrotasks();
      return app;
    }

    test('is reported after 10 seconds', fakeAsync(() {
      final app = bootstrap();
      final remove = app.injector.get<PendingTasks>(PendingTasks).add();
      app.bootstrap(AppNgDef);
      tick(9999);
      expect(logs.where((l) => l.contains('NG0506')), isEmpty);
      tick(1);
      expect(logs.where((l) => l.contains('NG0506')).single, contains("didn't happen within 10000ms"));
      remove();
      flush();
      app.destroy();
    }));

    test('is not once it is stable or destroyed', fakeAsync(() {
      final app = bootstrap()..bootstrap(AppNgDef);
      flushMicrotasks();
      tick(20000);
      app.destroy();

      final other = bootstrap();
      other.injector.get<PendingTasks>(PendingTasks).add();
      other.bootstrap(AppNgDef);
      tick(1000);
      other.destroy();
      tick(20000);
      expect(logs.where((l) => l.contains('NG0506')), isEmpty);
    }));
  });
}
