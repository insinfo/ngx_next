// Port of ng-devtools-backend/src/lib/profiling/ (profiler/shared.ts,
// profiler/native.ts, capture.ts): turns the framework profiler events into
// DevTools `ProfilerFrame`s.
import 'dart:async';

import '../../core/debug/debug.dart';
import '../protocol/messages.dart' as p;
import 'directive_forest.dart';

/// Profiler hooks (Angular's `Hooks`).
class ProfilerHooks {
  const ProfilerHooks({
    this.onCreate,
    this.onDestroy,
    this.onChangeDetectionStart,
    this.onChangeDetectionEnd,
    this.onLifecycleHookStart,
    this.onLifecycleHookEnd,
    this.onOutputStart,
    this.onOutputEnd,
  });

  final void Function(Object directive, Object? node, int id, bool isComponent, p.ElementPosition position)? onCreate;
  final void Function(Object directive, Object? node, int id, bool isComponent, p.ElementPosition position)? onDestroy;
  final void Function(Object component, Object? node, int id, p.ElementPosition position)? onChangeDetectionStart;
  final void Function(Object component, Object? node, int id, p.ElementPosition position)? onChangeDetectionEnd;
  final void Function(Object directive, String hook, Object? node, int id, bool isComponent)? onLifecycleHookStart;
  final void Function(Object directive, String hook, Object? node, int id, bool isComponent)? onLifecycleHookEnd;
  final void Function(Object directive, String output, Object? node, int? id, bool isComponent)? onOutputStart;
  final void Function(Object directive, String output, Object? node, int? id, bool isComponent)? onOutputEnd;
}

/// Port of `NgProfiler`: subscribes to the framework profiler and maps its
/// events to [ProfilerHooks] with DevTools ids/positions.
class NgxDevToolsProfiler {
  NgxDevToolsProfiler(this._tracker) {
    _removeProfiler = setProfiler(_onEvent);
  }

  final IdentityTracker _tracker;
  final List<ProfilerHooks> _hooks = [];
  late final void Function() _removeProfiler;
  bool _inChangeDetection = false;
  Object? _lastDirectiveInstance;
  final StreamController<void> _changeDetection = StreamController<void>.broadcast(sync: true);

  /// Fires once per change detection pass (after it ends).
  Stream<void> get changeDetection => _changeDetection.stream;

  void subscribe(ProfilerHooks hooks) => _hooks.add(hooks);

  void unsubscribe(ProfilerHooks hooks) => _hooks.remove(hooks);

  void destroy() {
    _removeProfiler();
    _tracker.destroy();
    _changeDetection.close();
  }

  /// Reports directives created/removed between two indexing passes.
  void onIndexForest(List<IndexedDirective> newNodes, List<IndexedDirective> removedNodes) {
    for (final n in newNodes) {
      final position = _tracker.getDirectivePosition(n.directive);
      final id = _tracker.getDirectiveId(n.directive);
      if (id == null || position == null) continue;
      for (final h in List.of(_hooks)) {
        h.onCreate?.call(n.directive, getHostElement(n.directive), id, n.isComponent, position);
      }
    }
    for (final n in removedNodes) {
      final position = _tracker.getDirectivePosition(n.directive);
      final id = _tracker.getDirectiveId(n.directive);
      if (id == null || position == null) continue;
      for (final h in List.of(_hooks)) {
        h.onDestroy?.call(n.directive, getHostElement(n.directive), id, n.isComponent, position);
      }
    }
  }

  void _onEvent(ProfilerEvent event, Object? instance, Object? eventFn) {
    switch (event) {
      case ProfilerEvent.templateUpdateStart:
        _templateUpdateStart(instance);
      case ProfilerEvent.templateUpdateEnd:
        _templateUpdateEnd(instance);
      case ProfilerEvent.lifecycleHookStart:
      case ProfilerEvent.lifecycleHookEnd:
        if (instance == null) return;
        final id = _tracker.getDirectiveId(instance);
        final hook = eventFn is String && p.lifecycleHookNames.contains(eventFn) ? eventFn : null;
        if (id == null || hook == null) return;
        final isComponent = _tracker.isComponent[instance] ?? false;
        final node = getHostElement(instance);
        for (final h in List.of(_hooks)) {
          if (event == ProfilerEvent.lifecycleHookStart) {
            h.onLifecycleHookStart?.call(instance, hook, node, id, isComponent);
          } else {
            h.onLifecycleHookEnd?.call(instance, hook, node, id, isComponent);
          }
        }
      case ProfilerEvent.outputStart:
      case ProfilerEvent.outputEnd:
        if (instance == null) return;
        final id = _tracker.getDirectiveId(instance);
        if (id == null) return;
        final isComponent = _tracker.isComponent[instance] ?? false;
        final node = getHostElement(instance);
        final name = '${eventFn ?? ''}';
        for (final h in List.of(_hooks)) {
          if (event == ProfilerEvent.outputStart) {
            h.onOutputStart?.call(instance, name, node, id, isComponent);
          } else {
            h.onOutputEnd?.call(instance, name, node, id, isComponent);
          }
        }
      default:
        // Bootstrap, sync, after-render, host bindings, dynamic components
        // and defer events are not used by the DevTools profiler (like
        // Angular's NgProfiler).
        break;
    }
  }

  void _templateUpdateStart(Object? context) {
    if (!_inChangeDetection) {
      _inChangeDetection = true;
      scheduleMicrotask(() {
        if (!_changeDetection.isClosed) _changeDetection.add(null);
        _inChangeDetection = false;
      });
    }
    var target = context;
    if (target == null || !_tracker.hasDirective(target)) {
      target = _lastDirectiveInstance;
    } else {
      _lastDirectiveInstance = target;
    }
    if (target == null) return;
    final id = _tracker.getDirectiveId(target);
    final position = _tracker.getDirectivePosition(target);
    if (id == null || position == null) return;
    for (final h in List.of(_hooks)) {
      h.onChangeDetectionStart?.call(target, getHostElement(target), id, position);
    }
  }

  void _templateUpdateEnd(Object? context) {
    final target = context != null && _tracker.hasDirective(context) ? context : _lastDirectiveInstance;
    if (target == null) return;
    final id = _tracker.getDirectiveId(target);
    final position = _tracker.getDirectivePosition(target);
    if (id == null || position == null) return;
    for (final h in List.of(_hooks)) {
      h.onChangeDetectionEnd?.call(target, getHostElement(target), id, position);
    }
  }
}

/// Port of capture.ts: records a [p.ProfilerFrame] per change detection.
class ProfilerCapture {
  ProfilerCapture(this._manager, this._profiler, {bool Function(Object node)? isCustomElement})
      : _isCustomElement = isCustomElement ?? ((_) => false);

  final DirectiveForestManager _manager;
  final NgxDevToolsProfiler _profiler;
  final bool Function(Object node) _isCustomElement;
  final Stopwatch _clock = Stopwatch()..start();

  bool _inProgress = false;
  bool _inChangeDetection = false;
  Map<Object, p.DirectiveProfile> _eventMap = Map.identity();
  num _frameDuration = 0;
  ProfilerHooks? _hooks;

  bool get inProgress => _inProgress;

  double _now() => _clock.elapsedMicroseconds / 1000;

  String _name(Object directive) => debugClassNameOf(directive);

  bool _isElement(Object? node) => node != null && _isCustomElement(node);

  void start(void Function(p.ProfilerFrame frame) onFrame) {
    if (_inProgress) throw StateError('Recording already in progress');
    _eventMap = Map.identity();
    _inProgress = true;
    _manager.tracker.selectMode('preservation');
    _hooks = _createHooks(onFrame);
    _profiler.subscribe(_hooks!);
  }

  p.ProfilerFrame stop() {
    final result = _flushBuffer();
    final hooks = _hooks;
    if (hooks != null) _profiler.unsubscribe(hooks);
    _inProgress = false;
    _hooks = null;
    _manager.tracker.selectMode('normal');
    return result;
  }

  p.DirectiveProfile _profile(Object directive, Object? node, bool isComponent, {bool cd = false}) =>
      _eventMap.putIfAbsent(
        directive,
        () => p.DirectiveProfile(
          isElement: _isElement(node),
          name: _name(directive),
          isComponent: isComponent,
          changeDetection: cd ? 0 : null,
        ),
      );

  ProfilerHooks _createHooks(void Function(p.ProfilerFrame) onFrame) {
    final timeStart = <String, double>{};
    String key(Object directive, String label) => '${_name(directive)}#$label';
    return ProfilerHooks(
      onCreate: (directive, node, _, isComponent, __) {
        _eventMap[directive] = p.DirectiveProfile(
          isElement: _isElement(node),
          name: _name(directive),
          isComponent: isComponent,
        );
      },
      onChangeDetectionStart: (component, node, _, __) {
        timeStart[key(component, 'changeDetection')] = _now();
        if (!_inChangeDetection) {
          _inChangeDetection = true;
          // TODO(ngx): Angular reads the triggering task from Zone.js
          // (`Zone.currentTask.source`); ngx is zoneless, so the source is
          // empty like in zoneless Angular apps.
          const source = '';
          scheduleMicrotask(() {
            _inChangeDetection = false;
            if (_inProgress) onFrame(_flushBuffer(source));
          });
        }
        _profile(component, node, true, cd: true);
      },
      onChangeDetectionEnd: (component, _, __, ___) {
        final profile = _eventMap[component];
        final start = timeStart[key(component, 'changeDetection')];
        if (profile == null || start == null) return;
        final duration = _now() - start;
        profile.changeDetection = (profile.changeDetection ?? 0) + duration;
        _frameDuration += duration;
      },
      onDestroy: (directive, node, _, isComponent, __) {
        _profile(directive, node, isComponent);
      },
      onLifecycleHookStart: (directive, hook, node, _, isComponent) {
        timeStart[key(directive, hook)] = _now();
        _profile(directive, node, isComponent);
      },
      onLifecycleHookEnd: (directive, hook, _, __, ___) {
        final dir = _eventMap[directive];
        final start = timeStart[key(directive, hook)];
        if (start == null || dir == null) return;
        final duration = _now() - start;
        dir.lifecycle[hook] = (dir.lifecycle[hook] ?? 0) + duration;
        _frameDuration += duration;
      },
      onOutputStart: (directive, output, node, _, isComponent) {
        timeStart[key(directive, output)] = _now();
        _profile(directive, node, isComponent);
      },
      onOutputEnd: (directive, output, _, __, ___) {
        final entry = _eventMap[directive];
        final start = timeStart[key(directive, output)];
        if (start == null || entry == null) return;
        final duration = _now() - start;
        entry.outputs[output] = (entry.outputs[output] ?? 0) + duration;
        _frameDuration += duration;
      },
    );
  }

  static void _insertOrMerge(p.ElementProfile last, p.DirectiveProfile profile) {
    for (final d in last.directives) {
      if (d.name != profile.name) continue;
      d.changeDetection = (d.changeDetection ?? 0) + (profile.changeDetection ?? 0);
      profile.lifecycle.forEach((k, v) => d.lifecycle[k] = (d.lifecycle[k] ?? 0) + v);
      profile.outputs.forEach((k, v) => d.outputs[k] = (d.outputs[k] ?? 0) + v);
      return;
    }
    last.directives.add(profile);
  }

  static void _setSparse(List<p.ElementProfile?> list, int index, p.ElementProfile value) {
    while (list.length <= index) {
      list.add(null);
    }
    list[index] = value;
  }

  static void _insertElementProfile(
      List<p.ElementProfile?> frames, p.ElementPosition position, p.DirectiveProfile? profile) {
    if (profile == null) return;
    var current = frames;
    for (var i = 0; i < position.length - 1; i++) {
      final pos = position[i];
      if (pos >= current.length || current[pos] == null) return;
      current = current[pos]!.children;
    }
    final lastIdx = position.last;
    var last = lastIdx < current.length ? current[lastIdx] : null;
    if (last == null) {
      last = p.ElementProfile();
      _setSparse(current, lastIdx, last);
    }
    _insertOrMerge(last, profile);
  }

  p.ProfilerFrame _prepareInitialFrame(String source, num duration) {
    final frame = p.ProfilerFrame(source: source, duration: duration);
    void traverse(ComponentTreeNode node, List<p.ElementProfile?> children) {
      p.ElementPosition? position;
      if (node.component != null) {
        position = _manager.getDirectivePosition(node.component!.instance);
      } else if (node.directives?.isNotEmpty == true) {
        position = _manager.getDirectivePosition(node.directives!.first.instance);
      } else if (node.controlFlowBlock != null) {
        position = _manager.getDirectivePosition(node.controlFlowBlock!);
      }
      if (position == null) return;
      final directives = [
        for (final d in node.directives ?? const <DirectiveInstanceType>[])
          p.DirectiveProfile(isComponent: false, isElement: false, name: _name(d.instance)),
        if (node.component != null)
          p.DirectiveProfile(
              isElement: node.component!.isElement, isComponent: true, name: _name(node.component!.instance)),
      ];
      final result = p.ElementProfile(directives: directives, type: switch (node.controlFlowBlock?['type']) {
            null => 'element',
            final type => type == p.ControlFlowBlockType.forBlock.index ? 'for' : 'defer',
          });
      _setSparse(children, position.last, result);
      for (final c in node.children) {
        traverse(c, result.children);
      }
    }

    for (final n in _manager.getIndexedDirectiveForest()) {
      traverse(n, frame.directives);
    }
    return frame;
  }

  p.ProfilerFrame _flushBuffer([String source = '']) {
    final entries = <(p.ElementPosition, Object)>[];
    for (final dir in _eventMap.keys) {
      final position = _manager.getDirectivePosition(dir);
      if (position != null) entries.add((position, dir));
    }
    entries.sort((a, b) => _lexicographicOrder(a.$1, b.$1));
    final result = _prepareInitialFrame(source, _frameDuration);
    _frameDuration = 0;
    for (final (position, dir) in entries) {
      _insertElementProfile(result.directives, position, _eventMap[dir]);
    }
    _eventMap = Map.identity();
    return result;
  }

  static int _lexicographicOrder(List<int> a, List<int> b) {
    if (a.length != b.length) return a.length < b.length ? -1 : 1;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return 0;
  }
}
