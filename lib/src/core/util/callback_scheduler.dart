// Port of angular/packages/core/src/util/callback_scheduler.ts.
//
// The animation-frame half of the race is platform specific: browsers use
// `requestAnimationFrame` (selected by conditional import), other platforms
// only have the timer, like Angular when `requestAnimationFrame` is not a
// function.
import 'dart:async';

import 'callback_scheduler_vm.dart' if (dart.library.js_interop) 'callback_scheduler_web.dart' as platform;

/// Runs [callback] once, on whichever comes first: the next animation frame
/// or a zero-delay timer (a pending view transition blocks animation frames,
/// angular/angular#54544). Returns a function cancelling the callback.
///
/// Both halves run in the zone that is current when this is called (the
/// animation frame callback is bound to it explicitly: JS-interop callbacks
/// do not carry Dart zones).
void Function() scheduleCallbackWithRafRace(void Function() callback) {
  var done = false;
  Timer? timer;
  void Function()? cancelFrame;
  void cleanup() {
    done = true;
    timer?.cancel();
    timer = null;
    final cancel = cancelFrame;
    cancelFrame = null;
    cancel?.call();
  }

  void run() {
    if (done) return;
    cleanup();
    callback();
  }

  timer = Timer(Duration.zero, run);
  cancelFrame = platform.requestFrame(Zone.current.bindCallback(run));
  return cleanup;
}

/// Runs [callback] in a microtask. Returns a function cancelling it.
void Function() scheduleCallbackWithMicrotask(void Function() callback) {
  var cancelled = false;
  scheduleMicrotask(() {
    if (!cancelled) callback();
  });
  return () => cancelled = true;
}
