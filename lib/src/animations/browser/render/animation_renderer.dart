// Port of angular/packages/animations/browser/src/render/animation_renderer.ts:
// `AnimationRendererFactory`.
//
// ngx renderers are their own renderer factory: the factory is the
// application renderer (a [BaseAnimationRenderer] over the platform
// renderer, Angular's `createRenderer(null, null)` result) and holds the
// state shared by the renderers it creates.
import 'dart:async';

import '../../../core/di/injector.dart' show Injector;
import '../../../core/render/renderer.dart';
import '../../../core/zone/ng_zone.dart' show NgZone;
import '../../animation_metadata.dart' show AnimationTriggerMetadata;
import 'animation_engine_next.dart';
import 'renderer.dart';

/// Creates the renderers of an application with legacy animations: wraps
/// the platform renderer ([delegate]) so the [engine] sees insertions,
/// removals and `@` bindings (Angular's `AnimationRendererFactory`).
class AnimationRendererFactory extends BaseAnimationRenderer {
  AnimationRendererFactory(Renderer delegate, AnimationEngine engine, this._zone) : super('', delegate, engine) {
    factory = this;
    engine.onRemovalComplete = (Object element, Object? context) {
      if (context is Renderer) context.removeChild(null, element);
    };
    _rendererCache[delegate] = this;
  }

  final NgZone _zone;
  int _currentId = 0;
  int _microtaskId = 1;
  List<(void Function(Object), Object)> _animationCallbacksBuffer = [];
  final Map<Renderer, BaseAnimationRenderer> _rendererCache = Map<Renderer, BaseAnimationRenderer>.identity();
  int _cdRecurDepth = 0;

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) {
    // The delegates are cached to find out which cached base renderer can be
    // used for which delegate.
    final delegate = this.delegate.createRenderer(hostElement, type);
    final animations = type?.animations;
    if (hostElement == null || type == null || animations == null) return _getOrCreateBaseRenderer(delegate);
    final componentId = type.id;
    final namespaceId = '$componentId-$_currentId';
    _currentId++;
    engine.register(namespaceId, hostElement);
    _registerTriggers(engine, componentId, namespaceId, hostElement, animations);
    return AnimationRenderer(this, namespaceId, delegate, engine);
  }

  /// A base renderer for [delegate] (components without animations).
  /// Removed from the cache when destroyed, since it may reference detached
  /// DOM nodes.
  BaseAnimationRenderer _getOrCreateBaseRenderer(Renderer delegate) {
    var renderer = _rendererCache[delegate];
    if (renderer == null) {
      renderer = BaseAnimationRenderer('', delegate, engine, () => _rendererCache.remove(delegate))..factory = this;
      _rendererCache[delegate] = renderer;
    }
    return renderer;
  }

  @override
  void begin() {
    _cdRecurDepth++;
    delegate.begin();
  }

  void _scheduleCountTask() {
    scheduleMicrotask(() => _microtaskId++);
  }

  /// Runs an animation listener: right away for events of an earlier
  /// flush, else batched in a microtask, in the Angular zone (Angular's
  /// `scheduleListenerCallback`).
  void scheduleListenerCallback(int count, void Function(Object) fn, Object data) {
    if (count >= 0 && count < _microtaskId) {
      _zone.run(() => fn(data));
      return;
    }
    final animationCallbacksBuffer = _animationCallbacksBuffer;
    if (animationCallbacksBuffer.isEmpty) {
      scheduleMicrotask(() {
        _zone.run(() {
          for (final (callback, event) in animationCallbacksBuffer) {
            callback(event);
          }
          _animationCallbacksBuffer = [];
        });
      });
    }
    animationCallbacksBuffer.add((fn, data));
  }

  @override
  void end() {
    _cdRecurDepth--;
    // Prevents animations from running twice when an inner component runs
    // change detection while a parent component inserted it.
    if (_cdRecurDepth == 0) {
      _zone.runOutsideAngular(() {
        _scheduleCountTask();
        engine.flush(_microtaskId);
      });
    }
    delegate.end();
  }

  @override
  Future<void> whenRenderingDone() => engine.whenRenderingDone();

  @override
  void attachApplication(Injector injector) => delegate.attachApplication(injector);
}

/// Registers animation triggers (including nested lists of triggers) with
/// the engine.
void _registerTriggers(
    AnimationEngine engine, String componentId, String namespaceId, Object hostElement, List<Object?> triggers) {
  for (final trigger in triggers) {
    if (trigger is List<Object?>) {
      _registerTriggers(engine, componentId, namespaceId, hostElement, trigger);
    } else if (trigger is AnimationTriggerMetadata) {
      engine.registerTrigger(componentId, namespaceId, hostElement, trigger.name, trigger);
    } else {
      throw ArgumentError.value(trigger, 'animations', 'expected an animation trigger (trigger(...)) or a list of them');
    }
  }
}
