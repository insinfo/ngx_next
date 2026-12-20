// `@defer` triggers outside the browser. The server never attaches regular
// triggers (it renders placeholders); this implementation serves VM-hosted
// renderers such as tests.
import 'dart:async';

import 'idle_service.dart';
import 'triggers.dart';

class PlatformDeferTriggers extends DeferTriggers {
  const PlatformDeferTriggers();

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    final timer = Timer(_idleDelay(timeout), callback);
    return timer.cancel;
  }

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) {
    // There is no viewport: the trigger never fires (as on the server).
    return () {};
  }
}

// No idle detection: run after the current event loop turn (or the timeout,
// which bounds the wait in browsers too).
Duration _idleDelay(int? timeout) => Duration(milliseconds: timeout ?? 0);

/// The default `IDLE_SERVICE`.
class PlatformIdleService implements IdleService {
  final Map<int, Timer> _timers = {};
  int _lastId = 0;

  @override
  int requestOnIdle(void Function([IdleDeadline? deadline]) callback, {int? timeout}) {
    final id = ++_lastId;
    _timers[id] = Timer(_idleDelay(timeout), () {
      _timers.remove(id);
      callback();
    });
    return id;
  }

  @override
  void cancelOnIdle(int id) => _timers.remove(id)?.cancel();
}
