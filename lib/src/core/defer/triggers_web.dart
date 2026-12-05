// `@defer` triggers in the browser: ports of IdleScheduler / IdleService
// (requestIdleCallback buckets), and of the DOM triggers of
// packages/core/primitives/defer/src/triggers.ts (shared capture/passive
// listeners per element, IntersectionObservers shared per option set).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../render/renderer.dart';
import 'triggers.dart';

class PlatformDeferTriggers extends DeferTriggers {
  const PlatformDeferTriggers();

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) => _IdleScheduler.instance.add(callback, timeout);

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
// Idle (Angular's IdleScheduler over requestIdleCallback)
// ---------------------------------------------------------------------------

class _IdleBucket {
  int? idleId;
  final Set<void Function()> queue = {};
}

class _IdleScheduler {
  static final _IdleScheduler instance = _IdleScheduler();

  final Map<String, _IdleBucket> _buckets = {};
  final Map<void Function(), String> _callbackBucket = {};

  void Function() add(void Function() callback, int? timeout) {
    final key = timeout == null ? '' : '$timeout';
    _callbackBucket[callback] = key;
    final bucket = _buckets[key] ??= _IdleBucket();
    bucket.queue.add(callback);
    _schedule(bucket, key, timeout);
    return () => _remove(callback);
  }

  void _remove(void Function() callback) {
    final key = _callbackBucket.remove(callback);
    if (key == null) return;
    final bucket = _buckets[key];
    if (bucket == null) return;
    bucket.queue.remove(callback);
    if (bucket.queue.isEmpty) {
      _cancel(bucket);
      _buckets.remove(key);
    }
  }

  void _schedule(_IdleBucket bucket, String key, int? timeout) {
    if (bucket.idleId != null) return;
    void run(web.IdleDeadline? deadline) {
      for (final cb in List<void Function()>.of(bucket.queue)) {
        try {
          // Each callback renders a defer block state; inserting its view
          // schedules change detection.
          cb();
        } finally {
          bucket.queue.remove(cb);
          _callbackBucket.remove(cb);
        }
        if (deadline != null && deadline.timeRemaining() == 0 && !deadline.didTimeout) break;
      }
      bucket.idleId = null;
      if (bucket.queue.isNotEmpty) {
        _schedule(bucket, key, timeout);
      } else if (identical(_buckets[key], bucket)) {
        _buckets.remove(key);
      }
    }

    if (_hasRequestIdleCallback) {
      final options = timeout == null ? web.IdleRequestOptions() : web.IdleRequestOptions(timeout: timeout);
      bucket.idleId = web.window.requestIdleCallback(((web.IdleDeadline d) => run(d)).toJS, options);
    } else {
      bucket.idleId = web.window.setTimeout((() => run(null)).toJS, 0.toJS);
    }
  }

  void _cancel(_IdleBucket bucket) {
    final id = bucket.idleId;
    if (id == null) return;
    if (_hasRequestIdleCallback) {
      web.window.cancelIdleCallback(id);
    } else {
      web.window.clearTimeout(id);
    }
    bucket.idleId = null;
  }
}

// Safari has no requestIdleCallback (Angular falls back to setTimeout).
final bool _hasRequestIdleCallback = (web.window as JSObject).has('requestIdleCallback');

// ---------------------------------------------------------------------------
// Hover / interaction (shared capture + passive listeners per element)
// ---------------------------------------------------------------------------

final web.AddEventListenerOptions _listenerOptions = web.AddEventListenerOptions(capture: true, passive: true);

class _DeferEventEntry {
  _DeferEventEntry() {
    listener = ((web.Event _) {
      for (final cb in List<void Function()>.of(callbacks)) {
        cb();
      }
    }).toJS;
  }

  final Set<void Function()> callbacks = {};
  late final JSFunction listener;
}

class _EventTriggers {
  _EventTriggers(this.events);
  final List<String> events;
  final Expando<_DeferEventEntry> _entries = Expando<_DeferEventEntry>();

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

final Expando<Map<String, _DeferEventEntry>> _viewportTriggers = Expando<Map<String, _DeferEventEntry>>();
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
      _viewportTriggers[current.target]?[key]?.listener.callAsFunction();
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
