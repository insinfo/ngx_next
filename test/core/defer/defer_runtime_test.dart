// `@defer` runtime with hand-written views in the shape the ngx compiler
// emits: state transitions, `minimum` / `after` timing, dependency loading
// (shared state, failures, interceptor), testing behavior and cleanup.
import 'dart:async';

import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/defer/defer.dart';
import 'package:ngx_next/src/core/defer/triggers.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

class Host {
  bool cond = false;
}

/// Configures the next bootstrapped host.
late DeferBlockDetails _details;
int _blocks = 1;
void Function(DeferBlock block) _setup = (_) {};
void Function(DeferBlock block, Host ctx)? _update;

// @defer (...) { M } @placeholder { P } @loading { L } @error { E }
final class _HostView extends ComponentView<Host> {
  _HostView(super.ref);

  final List<DeferBlock> blocks = [];

  @override
  void createView() {
    final r = renderer;
    for (var i = 0; i < _blocks; i++) {
      final a = r.createComment('');
      r.appendChild(hostElement, a);
      final DeferBlock c;
      addContainer(c = DeferBlock(this, a, _details, _factory));
      blocks.add(c);
      _setup(c);
    }
  }

  @override
  void updateView() {
    final update = _update;
    if (update == null) return;
    for (final c in blocks) {
      update(c, ctx);
    }
  }

  View? _factory(DeferBlockState state) => switch (state) {
        DeferBlockState.placeholder => _details.hasPlaceholder ? _TextView(this, 'P') : null,
        DeferBlockState.loading => _details.hasLoading ? _TextView(this, 'L') : null,
        DeferBlockState.complete => _TextView(this, 'M'),
        DeferBlockState.error => _details.hasError ? _TextView(this, 'E') : null,
      };
}

final class _TextView extends EmbeddedView<_HostView> {
  _TextView(super.declaration, this.text);
  final String text;

  @override
  void createView() => root(renderer.createText(text));
}

final hostDef = ComponentDef<Host>(type: Host, selector: 'x-host', factory: Host.new, template: _HostView.new);

class RecordingTriggers extends DeferTriggers {
  final idle = <void Function()>[];

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    idle.add(callback);
    return () => idle.remove(callback);
  }

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) => () {};

  void fireIdle() {
    for (final cb in List.of(idle)) {
      cb();
    }
  }
}

class RecordingErrorHandler extends ErrorHandler {
  final errors = <Object>[];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

class FailingInterceptor implements DeferBlockDependencyInterceptor {
  @override
  DependencyResolverFn? intercept(DependencyResolverFn? dependencyFn) =>
      () => [Future<Object?>.error(StateError('intercepted'))];

  @override
  void setInterceptor(DependencyResolverFn? Function(DependencyResolverFn?) interceptorFn) {}
}

final triggers = RecordingTriggers();

Future<(ApplicationRef, ComponentRef<Host>, SElement)> boot(DeferBlockDetails details,
    {void Function(DeferBlock block)? setup,
    void Function(DeferBlock block, Host ctx)? update,
    int blocks = 1,
    String platformId = 'browser',
    List<Object> providers = const []}) async {
  _details = details;
  _blocks = blocks;
  _setup = setup ?? (_) {};
  _update = update;
  triggers.idle.clear();
  final doc = SDocument();
  doc.body.appendChild(SElement('x-host'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: platformId,
    document: doc,
    providers: [ValueProvider(DeferTriggers, triggers), ...providers],
  );
  final ref = app.bootstrap(hostDef);
  return (app, ref, doc.querySelector('x-host')!);
}

String text(SElement host) => host.textContent;

Future<void> delay(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test('on idle renders the placeholder, then loads and renders the main content', () async {
    final (app, _, host) =
        await boot(DeferBlockDetails(hasPlaceholder: true, hasLoading: true), setup: (c) => c.onIdle());
    await app.whenStable();
    expect(text(host), 'P');
    expect(triggers.idle, hasLength(1));
    triggers.fireIdle();
    // Loading is rendered synchronously, the main content once the
    // (eager) dependencies resolve.
    expect(text(host), 'L');
    await app.whenStable();
    expect(text(host), 'M');
  });

  test('when: placeholder while falsy, triggers once truthy', () async {
    final (app, ref, host) = await boot(DeferBlockDetails(hasPlaceholder: true),
        update: (c, ctx) => c.when(ctx.cond));
    await app.whenStable();
    expect(text(host), 'P');
    ref.instance.cond = true;
    app.tick();
    await app.whenStable();
    expect(text(host), 'M');
    // The block never goes back.
    ref.instance.cond = false;
    app.tick();
    expect(text(host), 'M');
  });

  test('placeholder minimum delays the next state', () async {
    final (app, _, host) = await boot(DeferBlockDetails(hasPlaceholder: true, placeholderMinimumTime: 80),
        setup: (c) => c.onIdle());
    await app.whenStable();
    triggers.fireIdle();
    await delay(20);
    expect(text(host), 'P');
    await delay(100);
    await app.whenStable();
    expect(text(host), 'M');
  });

  test('loading after / minimum: shown when loading is slow, kept for its minimum', () async {
    final (app, _, host) = await boot(
        DeferBlockDetails(
          hasPlaceholder: true,
          hasLoading: true,
          loadingAfterTime: 20,
          loadingMinimumTime: 100,
          dependencyResolverFn: () => [Future<Object?>.delayed(const Duration(milliseconds: 60))],
        ),
        setup: (c) => c.onIdle());
    await app.whenStable();
    triggers.fireIdle();
    // Before `after`: still the placeholder.
    expect(text(host), 'P');
    await delay(40);
    expect(text(host), 'L');
    // Dependencies loaded at ~60ms, but loading stays for its minimum.
    await delay(40);
    expect(text(host), 'L');
    await delay(80);
    await app.whenStable();
    expect(text(host), 'M');
  });

  test('failed dependencies render @error', () async {
    final (app, _, host) = await boot(
        DeferBlockDetails(
            hasPlaceholder: true,
            hasError: true,
            dependencyResolverFn: () => [Future<Object?>.error(StateError('chunk failed'))]),
        setup: (c) => c.onIdle());
    await app.whenStable();
    triggers.fireIdle();
    await app.whenStable();
    expect(text(host), 'E');
  });

  test('failed dependencies without @error report NG0750', () async {
    final handler = RecordingErrorHandler();
    final (app, _, host) = await boot(
        DeferBlockDetails(
            hasPlaceholder: true,
            componentName: 'Host',
            dependencyResolverFn: () => ['eager', Future<Object?>.error(StateError('chunk failed'))]),
        setup: (c) => c.onIdle(),
        providers: [ValueProvider(ErrorHandler, handler)]);
    await app.whenStable();
    triggers.fireIdle();
    await app.whenStable();
    expect(text(host), 'P');
    expect(handler.errors, hasLength(1));
    final message = handler.errors.single.toString();
    expect(message, startsWith('NG0750: Loading dependencies for `@defer` block failed, but no `@error` block was '
        "configured (used in the 'Host' component template)."));
    expect(message, contains('chunk failed'));
    expect(message, contains('https://angular.dev/errors/NG0750'));
  });

  test('the dependency interceptor replaces the loading function', () async {
    final (app, _, host) = await boot(DeferBlockDetails(hasPlaceholder: true, hasError: true),
        setup: (c) => c.onIdle(),
        providers: [ValueProvider(DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, FailingInterceptor())]);
    await app.whenStable();
    triggers.fireIdle();
    await app.whenStable();
    expect(text(host), 'E');
  });

  test('instances share the dependency loading of their declaration', () async {
    var loads = 0;
    final completer = Completer<Object?>();
    final details = DeferBlockDetails(
        hasLoading: true,
        dependencyResolverFn: () {
          loads++;
          return [completer.future];
        });
    final (app, ref, host) = await boot(details, blocks: 2, update: (c, ctx) => c.when(ctx.cond));
    ref.instance.cond = true;
    app.tick();
    expect(text(host), 'LL');
    expect(details.loadingState, DeferDependenciesLoadingState.inProgress);
    // The application waits for the dependencies.
    var stable = false;
    unawaited(app.whenStable().then((_) => stable = true));
    await delay(10);
    expect(stable, isFalse);
    completer.complete('dep');
    await app.whenStable();
    expect(stable, isTrue);
    expect(text(host), 'MM');
    expect(loads, 1);
    expect(details.loadingState, DeferDependenciesLoadingState.complete);
  });

  test('prefetching loads dependencies without rendering', () async {
    final details = DeferBlockDetails(hasPlaceholder: true);
    final (app, ref, host) = await boot(details, setup: (c) => c.prefetchOnImmediate(), update: (c, ctx) => c.when(ctx.cond));
    await app.whenStable();
    expect(details.loadingState, DeferDependenciesLoadingState.complete);
    expect(text(host), 'P');
    ref.instance.cond = true;
    app.tick();
    // Already loaded: the main content renders synchronously.
    expect(text(host), 'M');
  });

  test('manual behavior: triggers never fire, states render on demand', () async {
    final (app, ref, host) = await boot(DeferBlockDetails(hasPlaceholder: true, hasLoading: true),
        setup: (c) => c.onImmediate(),
        providers: [ValueProvider(DEFER_BLOCK_CONFIG, const DeferBlockConfig(behavior: DeferBlockBehavior.manual))]);
    await app.whenStable();
    final block = (ref.componentView as _HostView).blocks.single;
    expect(text(host), '');
    expect(block.state, isNull);
    block.renderState(DeferBlockState.loading);
    expect(text(host), 'L');
    block.renderState(DeferBlockState.complete);
    expect(text(host), 'M');
    expect(block.state, DeferBlockState.complete);
  });

  test('server: placeholders only, regular and prefetch triggers are not attached', () async {
    final details = DeferBlockDetails(hasPlaceholder: true);
    final (app, ref, host) = await boot(details,
        platformId: 'server',
        setup: (c) => c
          ..onIdle()
          ..prefetchOnIdle()
          ..onImmediate(),
        update: (c, ctx) => c.when(ctx.cond));
    ref.instance.cond = true;
    app.tick();
    await app.whenStable();
    expect(text(host), 'P');
    expect(triggers.idle, isEmpty);
    expect(details.loadingState, DeferDependenciesLoadingState.notStarted);
    expect(details.debugTriggers, containsAll(['on idle', 'prefetch on idle', 'on immediate', 'when <expression>']));
  });

  test('destroying the view removes pending triggers', () async {
    final (app, ref, _) =
        await boot(DeferBlockDetails(hasPlaceholder: true), setup: (c) => c..onIdle()..prefetchOnIdle(5));
    await app.whenStable();
    expect(triggers.idle, hasLength(2));
    ref.destroy();
    expect(triggers.idle, isEmpty);
  });

  test('a trigger firing removes the other triggers', () async {
    final (app, _, host) = await boot(DeferBlockDetails(hasPlaceholder: true),
        setup: (c) => c
          ..onIdle()
          ..onTimer(10));
    await app.whenStable();
    triggers.fireIdle();
    await app.whenStable();
    expect(text(host), 'M');
    expect(triggers.idle, isEmpty);
  });
}
