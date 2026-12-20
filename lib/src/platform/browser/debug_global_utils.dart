// Publishes the dev-mode debugging utilities on `window.ng`
// (angular/packages/core/src/render3/util/global_utils.ts).
//
// The utilities are Dart functions; this file adapts them to the console:
// DOM nodes pass through unchanged, Dart component/directive instances are
// presented as JS proxy objects whose properties are accessors generated from
// the compiler's ClassDebugInfo (reading returns the live value, assigning
// writes the Dart field and runs change detection on the owning component),
// signals become callable functions and lists/maps become arrays/objects.
// A proxy passed back to `ng.*` is unwrapped to the original Dart object.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/debug/chrome_dev_tools_performance.dart' 
    show enableProfiling, getComponentInstanceDeepLinkId;
import '../../core/debug/debug.dart';
import '../../core/di/injector.dart';
import '../../core/signals/api.dart' show Signal, WritableSignal;
import 'dom_renderer.dart' show BrowserDomEvent;
import 'signal_formatter.dart' show installDevToolsSignalFormatter;

/// Property of a proxy holding the boxed Dart object.
const String _dartRefKey = '__ngxDart__';

final Expando<JSObject> _proxies = Expando<JSObject>('ngxJsProxy');

JSObject get _objectCtor => globalContext['Object'] as JSObject;

/// Publishes the `ng` global (Angular's `publishDefaultGlobalUtils`).
/// Dev mode only: callers guard with `ngDevModeEnabled`.
void publishBrowserGlobalUtils() {
  publishDefaultGlobalUtils(_publishCore, publisher: _publish);
  installDevToolsSignalFormatter();
}

JSObject _ngObject() {
  final existing = globalContext[globalPublishExpandoKey];
  if (existing != null && existing.typeofEquals('object')) return existing as JSObject;
  final ng = JSObject();
  globalContext[globalPublishExpandoKey] = ng;
  return ng;
}

void _set(String name, JSFunction fn) => _ngObject()[name] = fn;

/// Publishes a non-core utility with up to three positional arguments.
void _publish(String name, Function fn) {
  _set(
      name,
      ((JSAny? a, JSAny? b, JSAny? c) {
        final args = [a, b, c];
        var n = args.length;
        while (n > 0 && args[n - 1] == null) {
          n--;
        }
        return toJsDebugValue(Function.apply(fn, [for (var i = 0; i < n; i++) fromJsDebugValue(args[i])]));
      }).toJS);
}

void _publishCore() {
  _set('getComponent', ((JSAny? el) => toJsDebugValue(getComponent(_node(el)))).toJS);
  _set('getContext', ((JSAny? el) => toJsDebugValue(getContext(_node(el)))).toJS);
  _set('getOwningComponent', ((JSAny? x) => toJsDebugValue(getOwningComponent(_arg(x)))).toJS);
  _set('getRootComponents', ((JSAny? x) => toJsDebugValue(getRootComponents(_arg(x)))).toJS);
  _set('getInjector', ((JSAny? x) => toJsDebugValue(getInjector(_arg(x)))).toJS);
  _set('getDirectives', ((JSAny? el) => toJsDebugValue(getDirectives(_node(el)))).toJS);
  _set('getHostElement', ((JSAny? x) => toJsDebugValue(getHostElement(_arg(x)))).toJS);
  _set('getListeners', ((JSAny? el) => _listenersToJs(getListeners(_node(el)))).toJS);
  _set('applyChanges', ((JSAny? x) => applyChanges(_arg(x))).toJS);
  _set(
      'ɵgetComponentInstanceDeepLinkId',
      ((JSAny? x) {
        final instance = fromJsDebugValue(x);
        return instance == null ? null : getComponentInstanceDeepLinkId(instance)?.toJS;
      }).toJS);
  _set('isSignal', ((JSAny? x) => isSignal(fromJsDebugValue(x)).toJS).toJS);
  _set('getDirectiveMetadata', ((JSAny? x) => _metadataToJs(getDirectiveMetadata(fromJsDebugValue(x)))).toJS);
  _set(
      'ɵgetDependenciesFromInjectable',
      ((JSAny? injector, JSAny? token) {
        final r = getDependenciesFromInjectable(_injector(injector), _arg(token));
        if (r == null) return null;
        return _plain({
          'instance': toJsDebugValue(r.instance),
          'dependencies': [for (final d in r.dependencies) _injectedServiceToJs(d)].toJS,
        });
      }).toJS);
  _set(
      'ɵgetInjectorProviders',
      ((JSAny? injector) => [
            for (final p in getInjectorProviders(_injector(injector)))
              _plain({
                'token': toJsDebugValue(p.token),
                'provider': toJsDebugValue(p.provider),
                'isViewProvider': p.isViewProvider.toJS,
                if (p.importPath != null) 'importPath': toJsDebugValue(p.importPath),
              })
          ].toJS)
          .toJS);
  _set('ɵgetInjectorResolutionPath',
      ((JSAny? injector) => toJsDebugValue(getInjectorResolutionPath(_injector(injector)))).toJS);
  _set(
      'ɵgetInjectorMetadata',
      ((JSAny? injector) {
        final m = getInjectorMetadata(_injector(injector));
        if (m == null) return null;
        return _plain({'type': m.type.toJS, 'source': toJsDebugValue(m.source)});
      }).toJS);
  _set(
      'ɵsetProfiler',
      ((JSFunction? fn) {
        if (fn == null) {
          setProfiler(null);
          return null;
        }
        final remove = setProfiler((event, instance, eventFn) {
          fn.callAsFunction(null, event.index.toJS, toJsDebugValue(instance), toJsDebugValue(eventFn));
        });
        return (() => remove()).toJS;
      }).toJS);
  _set('ɵgetSignalGraph', ((JSAny? injector) => _signalGraphToJs(getSignalGraph(_injector(injector)))).toJS);
  _set(
      'ɵgetSignalTransitiveDependencies',
      ((JSAny? ids) => _signalGraphToJs(
          getSignalTransitiveDependencies([for (final i in (fromJsDebugValue(ids) as List? ?? const [])) '$i'])))
          .toJS);
  _set('toggleWatchSignal', ((JSString id) => toggleWatchSignal(id.toDart, log: _consoleLog)).toJS);
  _set('ɵgetTransferState', ((JSAny? injector) => toJsDebugValue(getTransferState(_injector(injector)))).toJS);
  _set('ɵgetControlFlowBlocks',
      ((JSAny? node) => [for (final b in getControlFlowBlocks(_node(node))) _controlFlowBlockToJs(b)].toJS).toJS);
  _set('enableProfiling', (() => enableProfiling().toJS).toJS);
}

void _consoleLog(String message) => web.console.log(message.toJS);

Object _node(JSAny? value) {
  final v = fromJsDebugValue(value);
  if (v == null) throw ArgumentError('Expecting a DOM node');
  return v;
}

Object _arg(JSAny? value) {
  final v = fromJsDebugValue(value);
  if (v == null) throw ArgumentError('Expecting an element, a component or a directive instance');
  return v;
}

Injector _injector(JSAny? value) {
  final v = fromJsDebugValue(value);
  if (v is Injector) return v;
  if (v != null) return getInjector(v);
  throw ArgumentError('Expecting an injector');
}

JSObject _plain(Map<String, JSAny?> fields) {
  final o = JSObject();
  fields.forEach((k, v) => o[k] = v);
  return o;
}

/// Angular's `ControlFlowBlock` (`type` is the index in
/// `ControlFlowBlockType`).
JSAny _controlFlowBlockToJs(ControlFlowBlock block) => _plain({
      'hostNode': toJsDebugValue(block.hostNode),
      'rootNodes': [for (final n in block.rootNodes) toJsDebugValue(n)].toJS,
      ...switch (block) {
        DeferBlockData() => {
            'type': 0.toJS,
            'state': block.state.toJS,
            'incrementalHydrationState': block.incrementalHydrationState.toJS,
            'hasErrorBlock': block.hasErrorBlock.toJS,
            'loadingBlock': _plain({
              'exists': block.loadingBlock.exists.toJS,
              'minimumTime': block.loadingBlock.minimumTime?.toJS,
              'afterTime': block.loadingBlock.afterTime?.toJS,
            }),
            'placeholderBlock': _plain({
              'exists': block.placeholderBlock.exists.toJS,
              'minimumTime': block.placeholderBlock.minimumTime?.toJS,
            }),
            'triggers': [for (final t in block.triggers) t.toJS].toJS,
          },
        ForLoopBlockData() => {
            'type': 1.toJS,
            'items': [for (final i in block.items) toJsDebugValue(i)].toJS,
            'hasEmptyBlock': block.hasEmptyBlock.toJS,
            'trackExpression': block.trackExpression.toJS,
          },
      },
    });

JSAny _injectedServiceToJs(InjectedService s) => _plain({
      'token': toJsDebugValue(s.token),
      'value': toJsDebugValue(s.value),
      'flags': toJsDebugValue(s.flags?.toJson()),
      'providedIn': toJsDebugValue(s.providedIn),
    });

JSAny _signalGraphToJs(DebugSignalGraph g) => _plain({
      'nodes': [
        for (final n in g.nodes)
          _plain({
            'kind': n.kind.name.toJS,
            'id': n.id.toJS,
            'epoch': n.epoch.toJS,
            'label': n.label?.toJS,
            if (n.hasValue) 'value': toJsDebugValue(n.value),
            if (n.error != null) 'error': '${n.error}'.toJS,
            'debuggableFn': toJsDebugValue(n.debuggableFn),
          })
      ].toJS,
      'edges': [
        for (final e in g.edges) _plain({'consumer': e.consumer.toJS, 'producer': e.producer.toJS})
      ].toJS,
    });

JSAny? _metadataToJs(DirectiveDebugMetadata? m) {
  if (m == null) return null;
  return _plain({
    'name': m.name.toJS,
    'inputs': toJsDebugValue(m.inputs),
    'outputs': toJsDebugValue(m.outputs),
    if (m.encapsulation != null) 'encapsulation': m.encapsulation!.code.toJS,
    if (m.onPush != null) 'onPush': m.onPush!.toJS,
    'framework': 'angular'.toJS,
  });
}

JSAny _listenersToJs(List<DebugListener> listeners) => [
      for (final l in listeners)
        _plain({
          'name': l.name.toJS,
          'element': toJsDebugValue(l.element),
          'callback': ((JSAny? event) {
            final cb = l.callback;
            if (l.type == 'dom') {
              final e = event as JSObject?;
              Function.apply(cb, [
                e != null && e.instanceOfString('Event') ? BrowserDomEvent(e as web.Event) : fromJsDebugValue(event)
              ]);
            } else {
              Function.apply(cb, [fromJsDebugValue(event)]);
            }
          }).toJS,
          'useCapture': l.useCapture.toJS,
          'type': l.type.toJS,
        })
    ].toJS;

/// Converts a Dart value to what the console shows for it.
JSAny? toJsDebugValue(Object? value) {
  if (value == null) return null;
  if (value is String) return value.toJS;
  if (value is bool) return value.toJS;
  if (value is num) return value.toJS;
  if (debugNodeAdapter.isNode(value)) return value as JSAny;
  if (value is Signal<Object?>) return _signalProxy(value);
  if (value is List) return [for (final e in value) toJsDebugValue(e)].toJS;
  if (value is Set) return [for (final e in value) toJsDebugValue(e)].toJS;
  if (value is Map) {
    final o = JSObject();
    value.forEach((k, v) => o['$k'] = toJsDebugValue(v));
    return o;
  }
  // No `value is JSAny` shortcut: under dart2js every Dart object is a JS
  // object, so the check cannot tell interop values from Dart instances.
  return _proxy(value);
}

/// The Dart object a value made by [toJsDebugValue] stands for, or null.
Object? dartObjectOfDebugValue(JSObject value) =>
    value.has(_dartRefKey) ? (value[_dartRefKey] as JSBoxedDartObject).toDart : null;

/// Converts a console value back to Dart, unwrapping proxies.
Object? fromJsDebugValue(JSAny? value) {
  if (value == null) return null;
  if (value.typeofEquals('object') || value.typeofEquals('function')) {
    final o = value as JSObject;
    if (o.has(_dartRefKey)) return (o[_dartRefKey] as JSBoxedDartObject).toDart;
    if (debugNodeAdapter.isNode(o)) return o;
    if (value.typeofEquals('function')) return value;
  }
  return value.dartify();
}

JSObject _signalProxy(Signal<Object?> signal) {
  final cached = _proxies[signal];
  if (cached != null) return cached;
  final JSObject fn = (() => toJsDebugValue(signal())).toJS;
  _defineValue(fn, _dartRefKey, signal.toJSBox);
  if (signal is WritableSignal<Object?>) {
    fn['set'] = ((JSAny? v) => signal.set(fromJsDebugValue(v))).toJS;
  }
  return _proxies[signal] = fn;
}

JSObject _proxy(Object instance) {
  final cached = _proxies[instance];
  if (cached != null) return cached;
  final o = JSObject();
  _defineValue(o, _dartRefKey, instance.toJSBox);
  final name = debugClassNameOf(instance);
  _defineValue(o, (globalContext['Symbol'] as JSObject)['toStringTag']!, name.toJS);
  if (instance is Injector) {
    o['get'] = ((JSAny? token) => toJsDebugValue(instance.get<Object?>(fromJsDebugValue(token)!, optional: true))).toJS;
  }
  final props = debugPropertiesOf(instance);
  if (props != null) {
    for (final p in props) {
      final descriptor = JSObject()
        ..['enumerable'] = true.toJS
        ..['configurable'] = true.toJS
        ..['get'] = (() => toJsDebugValue(p.read(instance))).toJS;
      final write = p.write;
      if (write != null) {
        descriptor['set'] = ((JSAny? v) {
          // JS has one number type: keep ints ints (dart2wasm dartifies
          // numbers as doubles).
          var value = fromJsDebugValue(v);
          final current = p.read(instance);
          if (value is double && current is int && value == value.truncateToDouble()) value = value.toInt();
          write(instance, value);
          _applyChangesFor(instance);
        }).toJS;
      }
      _objectCtor.callMethod('defineProperty'.toJS, o, p.name.toJS, descriptor);
    }
  } else {
    // TODO(ngx): non-directive objects have no compiler-generated
    // accessors; only their toString is shown.
    o['toString'] = (() => instance.toString().toJS).toJS;
  }
  return _proxies[instance] = o;
}

void _applyChangesFor(Object instance) {
  final owner = getOwningComponent(instance) ?? instance;
  try {
    applyChanges(owner);
  } on Object {
    // Not a live component (e.g. a plain object): nothing to refresh.
  }
}

void _defineValue(JSObject o, Object key, JSAny value) {
  final descriptor = JSObject()
    ..['value'] = value
    ..['enumerable'] = false.toJS;
  _objectCtor.callMethod('defineProperty'.toJS, o, key is String ? key.toJS : key as JSAny, descriptor);
}
