// `@defer` triggers outside the browser. The server never attaches regular
// triggers (it renders placeholders); this implementation serves VM-hosted
// renderers such as tests.
import 'dart:async';

import 'triggers.dart';

class PlatformDeferTriggers extends DeferTriggers {
  const PlatformDeferTriggers();

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    // No idle detection: run after the current event loop turn (or the
    // timeout, which bounds the wait in browsers too).
    final timer = Timer(Duration(milliseconds: timeout ?? 0), callback);
    return timer.cancel;
  }

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) {
    // There is no viewport: the trigger never fires (as on the server).
    return () {};
  }
}
