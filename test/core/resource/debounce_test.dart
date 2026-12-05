// Port of angular/packages/core/test/resource/debounce_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:test/test.dart';

/// Runs the scheduled effects (Angular's `TestBed.tick()`).
Future<void> tick() => Future<void>.delayed(Duration.zero);

/// Angular's `timeout(ms)`. Timings are 4x the spec's (10ms -> 40ms) to stay
/// stable on loaded machines.
Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

const int wait = 40;

EnvironmentInjector createInjector({Injector? parent, String platformId = 'browser'}) => EnvironmentInjector(
      [ValueProvider(PLATFORM_ID, platformId)],
      parent ?? Injector.nullInjector,
      scopes: {if (parent == null) 'root'},
    );

void main() {
  late EnvironmentInjector injector;

  setUp(() => injector = createInjector());
  tearDown(() => injector.destroy());

  test('starts in the resolved state', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'initial');
    await timeout(wait);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'initial');
  });

  test('debounces updates', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);
    expect(res.status(), ResourceStatus.resolved);

    source.set('updated');
    await tick();
    // Loading, but retains the previous value.
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');

    await timeout(wait ~/ 2);
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');

    await timeout(wait);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'updated');
  });

  test('restarts the debounce on rapid updates', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);

    source.set('update1');
    await tick();
    expect(res.status(), ResourceStatus.loading);

    await timeout(wait ~/ 2);
    source.set('update2');
    await tick();
    await timeout(wait ~/ 2 + 5); // Past the first deadline, not the second.
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');

    await timeout(wait);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'update2');
  });

  test('enters the error state if the source throws', () async {
    final val = signal('initial');
    final error = StateError('fail');
    final source = computed(() => val() == 'error' ? throw error : val());
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'initial');

    val.set('error');
    await tick();
    expect(res.status(), ResourceStatus.error);
    expect(res.error(), same(error));
  });

  test('cleans up the timer when the injector is destroyed', () async {
    final child = createInjector(parent: injector);
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: child);
    await tick();
    await timeout(wait);

    source.set('updated');
    await tick();
    expect(res.status(), ResourceStatus.loading);

    child.destroy();
    await timeout(wait + 10);
    // It did not update to resolved.
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');
  });

  test('supports a custom wait function returning a future', () async {
    final source = signal('initial');
    void Function() release = () {};
    var calls = 0;
    final res = debounced<String>(source.call, (String value, ResourceSnapshot<String> last) {
      calls++;
      final c = Completer<void>();
      release = () => c.complete();
      return c.future;
    }, injector: injector);
    expect(res.status(), ResourceStatus.resolved);

    await tick();
    release();
    await timeout();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'initial');

    source.set('updated');
    await tick();
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');

    release();
    await timeout();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'updated');
    expect(calls, 1);
  });

  test('supports a custom wait function returning null (synchronous)', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, (String value, ResourceSnapshot<String> last) => null,
        injector: injector);
    expect(res.status(), ResourceStatus.resolved);
    await tick();
    expect(res.value(), 'initial');

    source.set('updated');
    await tick();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'updated');
  });

  test('ignores a previous future when a new value arrives', () async {
    final source = signal('initial');
    final releases = <String, void Function()>{};
    final res = debounced<String>(source.call, (String value, ResourceSnapshot<String> last) {
      final c = Completer<void>();
      releases[value] = c.complete;
      return c.future;
    }, injector: injector);
    expect(res.status(), ResourceStatus.resolved);
    await tick();

    source.set('update1');
    await tick();
    expect(res.status(), ResourceStatus.loading);
    source.set('update2');
    await tick();
    expect(res.status(), ResourceStatus.loading);

    // Releasing the first future is ignored.
    releases['update1']!();
    await timeout();
    expect(res.status(), ResourceStatus.loading);
    expect(res.value(), 'initial');

    releases['update2']!();
    await timeout();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'update2');
  });

  test('does not reload for a value equal to the resolved one (default equality)', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);
    // An equal but not identical string.
    source.set(String.fromCharCodes('initial'.codeUnits));
    await tick();
    expect(res.status(), ResourceStatus.resolved);
  });

  test('does not restart the debounce for a value equal to the pending one', () async {
    final source = signal('initial');
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);

    source.set('update1');
    await tick();
    expect(res.status(), ResourceStatus.loading);

    await timeout(wait ~/ 2);
    source.set(String.fromCharCodes('update1'.codeUnits));
    await tick();
    await timeout(wait ~/ 2 + 10); // Past the first update's deadline.
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'update1');
  });

  test('uses a custom equality function', () async {
    final source = signal<(int, String)>((1, 'a'));
    final res = debounced<(int, String)>(source.call, wait, injector: injector, equal: (a, b) => a.$1 == b.$1);
    await tick();
    await timeout(wait);
    expect(res.value(), (1, 'a'));

    source.set((1, 'b')); // Different value, same id.
    await tick();
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), (1, 'a'));
  });

  test('stays in the error state until it recovers', () async {
    final val = signal('initial');
    final source = computed(() => val() == 'error' ? throw StateError('fail') : val());
    final res = debounced<String>(source.call, wait, injector: injector);
    await tick();
    await timeout(wait);
    expect(res.value(), 'initial');

    val.set('error');
    await tick();
    expect(res.status(), ResourceStatus.error);
    expect(res.error(), isNotNull);

    val.set('recovered');
    await tick();
    expect(res.status(), ResourceStatus.error);
    expect(res.error(), isNotNull);

    await timeout(wait + 10);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'recovered');
  });

  test('throws if used in the params of another resource', () {
    final res = resource<void, Resource<int>>(
      params: (_) => debounced<int>(signal(1).call, 1),
      loader: (_) async {},
      injector: injector,
    );
    expect(
        () => res.status(),
        throwsA(predicate(
            (e) => '$e'.contains('NG0992: Cannot create a resource inside the `params` of another resource'))));
    // The scheduled load effect would hit the same fatal error.
    res.destroy();
  });

  test('rejects a wait that is neither an int nor a wait function', () {
    expect(() => debounced<int>(signal(1).call, 'soon', injector: injector), throwsArgumentError);
  });
}
