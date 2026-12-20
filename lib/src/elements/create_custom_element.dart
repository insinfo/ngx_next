// Port of angular/packages/elements/src/create-custom-element.ts.
//
// Dart classes cannot extend HTMLElement: the class of the element is a
// constructor function written the way classes were before ES2015, with
// `Reflect.construct` creating the element (what custom elements require of
// non-class constructors).
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../common/util/js_values.dart';
import '../core/di/injector.dart';
import '../core/render/renderer.dart' show DomEvent;
import '../core/view/component_mirror.dart';
import '../core/view/view.dart';
import '../platform/browser/node_map.dart';
import 'component_element_strategy.dart';
import 'element_strategy.dart';
import 'utils.dart';

/// The class of a custom element backed by a component (Angular's
/// `NgElementConstructor`): define it with [defineCustomElement] or
/// `customElements.define`.
extension type NgElementConstructor._(JSFunction _) implements JSFunction {
  /// The attributes of the element: the inputs, in dash case.
  external JSArray<JSString> get observedAttributes;

  /// Creates an element. Its class must be defined. [injector] replaces the
  /// injector given to [createCustomElement].
  web.HTMLElement create([Injector? injector]) =>
      callAsConstructor<web.HTMLElement>(injector == null ? null : injector.toJSBox);
}

/// Defines [constructor] as the class of the elements named [name].
void defineCustomElement(String name, NgElementConstructor constructor) =>
    web.window.customElements.define(name, constructor);

@JS('Reflect')
extension type _Reflect._(JSObject _) implements JSObject {
  external static JSObject construct(JSFunction target, JSArray<JSAny?> arguments, JSFunction newTarget);
}

@JS('Object')
extension type _Object._(JSObject _) implements JSObject {
  external static JSObject create(JSObject? prototype);
  external static JSObject setPrototypeOf(JSObject object, JSObject prototype);
  external static JSObject defineProperty(JSObject object, String name, JSObject descriptor);
  external static bool hasOwn(JSObject object, String name);
}

@JS('HTMLElement')
external JSFunction get _htmlElement;

/// The state of an element.
class _ElementState {
  _ElementState(this.injector);
  final Injector? injector;
  NgElementStrategy? strategy;
  StreamSubscription<NgElementStrategyEvent>? events;
}

/// Creates the class of a custom element showing [component].
///
/// The inputs of the component are the properties of the element (named as
/// in the class) and its attributes (the template names in dash case:
/// `someInput` is `some-input`), and its outputs are custom events with the
/// value as `detail`. Attributes
/// are strings: inputs of other types need a `transform`
/// (`numberAttribute`, `booleanAttribute`).
///
/// Values cross to JavaScript with [inputToDart] and [valueToJS]: numbers,
/// strings, booleans, arrays and plain objects are converted, DOM and JS
/// objects are kept, and other Dart objects are boxed (`toJSBox`).
NgElementConstructor createCustomElement(
  ComponentDef<Object?> component, {
  required Injector injector,
  NgElementStrategyFactory? strategyFactory,
  Object? Function(JSAny? value) inputToDart = defaultInputToDart,
  JSAny? Function(Object? value) valueToJS = defaultValueToJS,
}) {
  component.ngxInit?.call();
  final inputs = reflectComponentType(component).inputs;
  final factory = strategyFactory ?? ComponentNgElementStrategyFactory(component);
  final attributes = {for (final i in inputs) camelToDashCase(i.templateName): i};
  final states = createNodeMap<_ElementState>();

  _ElementState stateOf(JSObject element) => states[element] ??= _ElementState(null);

  NgElementStrategy strategyOf(JSObject element) {
    final state = stateOf(element);
    final existing = state.strategy;
    if (existing != null) return existing;
    final strategy = state.strategy = factory.create(state.injector ?? injector);
    // Values set before the element was upgraded are properties of the
    // element itself, hiding those of its class.
    for (final (:propName, templateName: _, :transform) in inputs) {
      if (!_Object.hasOwn(element, propName)) continue;
      final value = element[propName];
      element.delete(propName.toJS);
      strategy.setInputValue(propName, inputToDart(value), transform);
    }
    return strategy;
  }

  final constructor = ((JSObject self, [JSAny? elementInjector]) {
    final element = _Reflect.construct(_htmlElement, <JSAny?>[].toJS, self['constructor']! as JSFunction);
    states[element] = _ElementState(elementInjector == null ? null : (elementInjector as JSBoxedDartObject).toDart as Injector);
    return element;
  }).toJSCaptureThis;

  final prototype = _Object.create(_htmlElement['prototype']! as JSObject);
  constructor['prototype'] = prototype;
  prototype['constructor'] = constructor;
  _Object.setPrototypeOf(constructor, _htmlElement);
  constructor['observedAttributes'] = [for (final a in attributes.keys) a.toJS].toJS;

  prototype['attributeChangedCallback'] =
      ((JSObject self, JSString name, JSString? oldValue, JSString? newValue, JSString? namespace) {
    final input = attributes[name.toDart]!;
    strategyOf(self).setInputValue(input.propName, newValue?.toDart, input.transform);
  }).toJSCaptureThis;

  prototype['connectedCallback'] = ((JSObject self) {
    final element = self as web.HTMLElement;
    final state = stateOf(self);
    final strategy = strategyOf(self);
    state.events ??= strategy.events.listen((e) {
      element.dispatchEvent(web.CustomEvent(e.name, web.CustomEventInit(detail: valueToJS(e.value))));
    });
    strategy.connect(element);
  }).toJSCaptureThis;

  prototype['disconnectedCallback'] = ((JSObject self) {
    final state = stateOf(self);
    state.strategy?.disconnect();
    state.events?.cancel();
    state.events = null;
  }).toJSCaptureThis;

  for (final (:propName, templateName: _, :transform) in inputs) {
    _Object.defineProperty(
        prototype,
        propName,
        JSObject()
          ..['get'] = ((JSObject self) => valueToJS(strategyOf(self).getInputValue(propName))).toJSCaptureThis
          ..['set'] = ((JSObject self, JSAny? value) {
            strategyOf(self).setInputValue(propName, inputToDart(value), transform);
          }).toJSCaptureThis
          ..['configurable'] = true.toJS
          ..['enumerable'] = true.toJS);
  }
  return NgElementConstructor._(constructor);
}

/// The Dart value of a property set on a custom element.
Object? defaultInputToDart(JSAny? value) {
  if (value == null) return null;
  if (value.isA<JSBoxedDartObject>()) return (value as JSBoxedDartObject).toDart;
  if (value.typeofEquals('object') && !value.isA<JSArray<JSAny?>>() && !_isPlainObject(value as JSObject)) return value;
  return dartOf(value);
}

/// The JS value of an input read from a custom element, or of an event.
JSAny? defaultValueToJS(Object? value) => switch (value) {
      null => null,
      bool() => value.toJS,
      num() => value.toJS,
      String() => value.toJS,
      List<Object?>() => [for (final v in value) defaultValueToJS(v)].toJS,
      Map<Object?, Object?>() => _toJSObject(value),
      // The events of template listeners, as outputs often emit.
      DomEvent(:final native) => native as JSObject,
      // ignore: invalid_runtime_check_with_js_interop_types
      JSObject() => value,
      _ => value.toJSBox,
    };

JSObject _toJSObject(Map<Object?, Object?> value) {
  final object = JSObject();
  value.forEach((k, v) => object['$k'] = defaultValueToJS(v));
  return object;
}

bool _isPlainObject(JSObject value) {
  final prototype = _getPrototypeOf(value);
  return prototype == null || _getPrototypeOf(prototype) == null;
}

@JS('Object.getPrototypeOf')
external JSObject? _getPrototypeOf(JSObject object);
