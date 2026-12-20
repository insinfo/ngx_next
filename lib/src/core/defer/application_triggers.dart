// The `@defer` triggers of an application: those of the platform, with the
// idle and timer schedulers of the application.
import '../di/injector.dart';
import 'idle_service.dart';
import 'timer_scheduler.dart';
import 'triggers.dart';

/// The `@defer` triggers of [injector]: the [DeferTriggers] provided, or those
/// of the platform.
DeferTriggers deferTriggersOf(Injector injector) =>
    injector.get<DeferTriggers?>(DeferTriggers, optional: true) ??
    injector.get<DeferTriggers>(_applicationTriggersToken);

const InjectionToken<DeferTriggers> _applicationTriggersToken =
    InjectionToken<DeferTriggers>('ApplicationDeferTriggers', providedIn: 'root', factory: _createTriggers);

DeferTriggers _createTriggers() => _ApplicationTriggers(DeferTriggers.platform(), inject<Injector>(Injector));

class _ApplicationTriggers extends ForwardingDeferTriggers {
  _ApplicationTriggers(super.delegate, this._injector);

  final Injector _injector;
  late final IdleScheduler _idle = _injector.get<IdleScheduler>(idleSchedulerToken);
  late final TimerScheduler _timers = _injector.get<TimerScheduler>(timerSchedulerToken);

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    // The scheduler identifies callbacks, which may be added several times.
    void run() => callback();
    _idle.add(run, timeout: timeout);
    return () => _idle.remove(run);
  }

  @override
  void Function() onTimer(int delay, void Function() callback) => _timers.add(delay, callback);
}
