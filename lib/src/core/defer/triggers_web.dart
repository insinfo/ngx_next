// `@defer` triggers in the browser: ports of RequestIdleCallbackService, and
// of the DOM triggers of packages/core/primitives/defer/src/triggers.ts
// (shared capture/passive listeners per element, IntersectionObservers shared
// per option set).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../platform/browser/node_map.dart';
import '../render/node_map.dart';
import '../render/renderer.dart';
import 'idle_service.dart';
import 'triggers.dart';

class PlatformDeferTriggers extends DeferTriggers {
  const PlatformDeferTriggers();

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    final id = _idleService.requestOnIdle(([_]) => callback(), timeout: timeout);
    return () => _idleService.cancelOnIdle(id);
  }

  @override
  void Function() onHover(Object element, void Function() callback, Renderer renderer) =>
      _hover.add(element as web.Element, callback);

  @override
  void Function() onInteraction(Object element, void Function() callback, Renderer renderer) =>
      _interaction.add(element as web.Element, callback);

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) =>
      _onViewport(element as web.Element, callback, options);
}

// ---------------------------------------------------------------------------
// Idle (requestIdleCallback)
// ---------------------------------------------------------------------------

final PlatformIdleService _idleService = PlatformIdleService();

/// The default `IDLE_SERVICE`.
class PlatformIdleService implements IdleService {
  @override
  int requestOnIdle(void Function([IdleDeadline? deadline]) callback, {int? timeout}) {
    if (!_hasRequestIdleCallback) return web.window.setTimeout((() => callback()).toJS, 0.toJS);
    final run = ((web.IdleDeadline deadline) => callback(_WebIdleDeadline(deadline))).toJS;
    return timeout == null
        ? web.window.requestIdleCallback(run)
        : web.window.requestIdleCallback(run, web.IdleRequestOptions(timeout: timeout));
  }

  @override
  void cancelOnIdle(int id) =>
      _hasRequestIdleCallback ? web.window.cancelIdleCallback(id) : web.window.clearTimeout(id);
}

class _WebIdleDeadline implements IdleDeadline {
  _WebIdleDeadline(this._deadline);
  final web.IdleDeadline _deadline;

  @override
  bool get didTimeout => _deadline.didTimeout;
  @override
  double timeRemaining() => _deadline.timeRemaining().toDouble();
}

// Safari has no requestIdleCallback (Angular falls back to setTimeout).
final bool _hasRequestIdleCallback = (web.window as JSObject).has('requestIdleCallback');

// ---------------------------------------------------------------------------
// Hover / interaction (shared capture + passive listeners per element)
// ---------------------------------------------------------------------------

final web.AddEventListenerOptions _listenerOptions = web.AddEventListenerOptions(capture: true, passive: true);

class _DeferEventEntry {
  final Set<void Function()> callbacks = {};

  /// Listener of DOM events running the callbacks.
  late final JSFunction listener = ((web.Event _) => run()).toJS;

  void run() {
    for (final callback in List<void Function()>.of(callbacks)) {
      callback();
    }
  }
}

class _EventTriggers {
  _EventTriggers(this.events);
  final List<String> events;
  final NodeMap<_DeferEventEntry> _entries = createNodeMap();

  void Function() add(web.Element trigger, void Function() callback) {
    var entry = _entries[trigger];
    if (entry == null) {
      entry = _entries[trigger] = _DeferEventEntry();
      for (final name in events) {
        trigger.addEventListener(name, entry.listener, _listenerOptions);
      }
    }
    final e = entry;
    e.callbacks.add(callback);
    return () {
      e.callbacks.remove(callback);
      if (e.callbacks.isEmpty && identical(_entries[trigger], e)) {
        _entries[trigger] = null;
        for (final name in events) {
          trigger.removeEventListener(name, e.listener, _listenerOptions);
        }
      }
    };
  }
}

final _EventTriggers _hover = _EventTriggers(const ['mouseenter', 'mouseover', 'focusin']);
final _EventTriggers _interaction = _EventTriggers(const ['click', 'keydown']);

// ---------------------------------------------------------------------------
// Viewport (IntersectionObservers shared per option set)
// ---------------------------------------------------------------------------

class _ObserverConfig {
  _ObserverConfig(this.observer);
  final web.IntersectionObserver observer;
  int count = 0;
}

final NodeMap<Map<String, _DeferEventEntry>> _viewportTriggers = createNodeMap();
final Map<String, _ObserverConfig> _observers = {};

String _observerKey(Map<String, Object?>? options) {
  if (options == null) return '';
  final threshold = options['threshold'];
  final t = threshold is List ? threshold.join('\n') : '$threshold';
  return '${options['rootMargin']}/${options['scrollMargin']}/$t';
}

web.IntersectionObserver _createObserver(String key, Map<String, Object?>? options) {
  void onEntries(JSArray<web.IntersectionObserverEntry> entries, web.IntersectionObserver _) {
    for (final current in entries.toDart) {
      if (!current.isIntersecting) continue;
      _viewportTriggers[current.target]?[key]?.run();
    }
  }

  final callback = onEntries.toJS;
  if (options == null) return web.IntersectionObserver(callback);
  final init = web.IntersectionObserverInit();
  final root = options['root'];
  if (root != null) init.root = root as JSObject;
  final rootMargin = options['rootMargin'];
  if (rootMargin != null) init.rootMargin = '$rootMargin';
  final scrollMargin = options['scrollMargin'];
  if (scrollMargin != null) init.scrollMargin = '$scrollMargin';
  final threshold = options['threshold'];
  if (threshold is num) {
    init.threshold = threshold.toJS;
  } else if (threshold is List) {
    init.threshold = [for (final t in threshold) (t as num).toJS].toJS;
  }
  return web.IntersectionObserver(callback, init);
}

void Function() _onViewport(web.Element trigger, void Function() callback, Map<String, Object?>? options) {
  final key = _observerKey(options);
  final config = _observers[key] ??= _ObserverConfig(_createObserver(key, options));
  var entry = _viewportTriggers[trigger]?[key];
  if (entry == null) {
    entry = _DeferEventEntry();
    config.observer.observe(trigger);
    (_viewportTriggers[trigger] ??= <String, _DeferEventEntry>{})[key] = entry;
    config.count++;
  }
  final e = entry;
  e.callbacks.add(callback);
  return () {
    if (!(_viewportTriggers[trigger]?.containsKey(key) ?? false)) return;
    e.callbacks.remove(callback);
    if (e.callbacks.isEmpty) {
      config.observer.unobserve(trigger);
      config.count--;
      final perTrigger = _viewportTriggers[trigger];
      if (perTrigger != null) {
        perTrigger.remove(key);
        if (perTrigger.isEmpty) _viewportTriggers[trigger] = null;
      }
    }
    if (config.count == 0) {
      config.observer.disconnect();
      _observers.remove(key);
    }
  };
}
