// Port of angular/packages/core/src/defer/idle_service.ts. The default
// service (requestIdleCallback in the browser) is the one of the platform's
// [DeferTriggers], which also buckets the callbacks of `@defer`.
import '../di/injector.dart';
import 'triggers.dart';

/// Schedules callbacks for when the browser is idle: used by `@defer (on
/// idle)` and [onIdle]. Replace it with [provideIdleServiceWith].
abstract interface class IdleService {
  /// Schedules [callback]; returns an id for [cancelOnIdle]. [timeout] is
  /// the longest time to wait, in milliseconds.
  int requestOnIdle(void Function() callback, {int? timeout});

  void cancelOnIdle(int id);
}

// ignore: constant_identifier_names
const InjectionToken<IdleService> IDLE_SERVICE = InjectionToken<IdleService>('IDLE_SERVICE');

/// Uses the [IdleService] provided as [useExisting] instead of the platform's.
EnvironmentProviders provideIdleServiceWith(Object useExisting) =>
    EnvironmentProviders([ExistingProvider(IDLE_SERVICE, useExisting)]);

/// The `@defer` triggers of [injector], with its [IdleService] if provided.
DeferTriggers deferTriggersOf(Injector injector) {
  final triggers = injector.get<DeferTriggers?>(DeferTriggers, optional: true) ?? _platformTriggers;
  final idle = injector.get<IdleService?>(IDLE_SERVICE, optional: true);
  return idle == null ? triggers : _IdleServiceTriggers(triggers, idle);
}

final DeferTriggers _platformTriggers = DeferTriggers.platform();

class _IdleServiceTriggers extends ForwardingDeferTriggers {
  const _IdleServiceTriggers(super.delegate, this._idle);
  final IdleService _idle;

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    final id = _idle.requestOnIdle(callback, timeout: timeout);
    return () => _idle.cancelOnIdle(id);
  }
}
