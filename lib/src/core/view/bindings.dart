// Runtime helpers for compiled template bindings: pipes, pure functions
// (Angular's ɵɵpipeBindN / ɵɵpureFunctionN), styling (ɵɵclassMap,
// ɵɵstyleMap, ɵɵclassProp, ɵɵstyleProp with Angular's precedence),
// two-way bindings (ɵɵtwoWayProperty / ɵɵtwoWayBindingSet) and template
// context reads.
import '../authoring.dart' show OutputRef;
import '../di/injector.dart';
import '../render/renderer.dart';
import '../sanitization/bypass.dart' show unwrapSafeValue;
import '../signals/api.dart' show WritableSignal;
import 'host_renderers.dart' show StylingLayer;
import 'view.dart';

// ---------------------------------------------------------------------------
// Pipes
// ---------------------------------------------------------------------------

/// Port of `ɵɵpipe`: creates a pipe instance for one usage site, in the
/// injection context of the element where it is used. Pipes implementing
/// [OnDestroy] are destroyed with the view.
P instantiatePipe<P>(PipeDef<P> def, Injector injector, View view) {
  if (ngDevModeEnabled) def = debugOverriddenDef(def);
  final pipe = createPipeOn(injector, view, def.factory);
  if (pipe is OnDestroy) view.addCleanup(pipe.ngOnDestroy);
  return pipe;
}

// ---------------------------------------------------------------------------
// Pure functions: memoized on argument identity (`Object.is`), used for
// pure pipes and for non-constant array/object literals in bindings, so
// `[items]="[a, b]"` keeps its identity while `a` and `b` don't change.
// ---------------------------------------------------------------------------

final class Pure0<R> {
  Pure0(this._fn);
  final R Function() _fn;
  bool _done = false;
  late R _r;

  R call() {
    if (_done) return _r;
    _done = true;
    return _r = _fn();
  }
}

final class Pure1<R, A> {
  Pure1(this._fn);
  final R Function(A) _fn;
  Object? _a = unset;
  late R _r;

  R call(A a) {
    if (looseIdentical(_a, a)) return _r;
    _a = a;
    return _r = _fn(a);
  }
}

final class Pure2<R, A, B> {
  Pure2(this._fn);
  final R Function(A, B) _fn;
  Object? _a = unset, _b = unset;
  late R _r;

  R call(A a, B b) {
    if (looseIdentical(_a, a) && looseIdentical(_b, b)) return _r;
    _a = a;
    _b = b;
    return _r = _fn(a, b);
  }
}

final class Pure3<R, A, B, C> {
  Pure3(this._fn);
  final R Function(A, B, C) _fn;
  Object? _a = unset, _b = unset, _c = unset;
  late R _r;

  R call(A a, B b, C c) {
    if (looseIdentical(_a, a) && looseIdentical(_b, b) && looseIdentical(_c, c)) return _r;
    _a = a;
    _b = b;
    _c = c;
    return _r = _fn(a, b, c);
  }
}

final class Pure4<R, A, B, C, D> {
  Pure4(this._fn);
  final R Function(A, B, C, D) _fn;
  Object? _a = unset, _b = unset, _c = unset, _d = unset;
  late R _r;

  R call(A a, B b, C c, D d) {
    if (looseIdentical(_a, a) && looseIdentical(_b, b) && looseIdentical(_c, c) && looseIdentical(_d, d)) {
      return _r;
    }
    _a = a;
    _b = b;
    _c = c;
    _d = d;
    return _r = _fn(a, b, c, d);
  }
}

/// Memo slot of a pure function over template literals. The typed
/// `pureFunctionN` helpers infer argument and result types at the call site
/// (`ngx.pureFunction2(_pf0, a, b, (a0, a1) => [a0, a1])` yields a
/// `List<T>`), like TypeScript does for Angular's `ɵɵpureFunctionN`.
final class PureSlot {
  List<Object?>? _args;
  Object? _result;

  @pragma('vm:prefer-inline')
  bool _same1(Object? a) {
    final p = _args;
    return p != null && looseIdentical(p[0], a);
  }
}

/// A constant literal, created once per binding and view: like every other
/// literal it belongs to its binding, which may change it.
R pureFunction0<R>(PureSlot slot, R Function() fn) {
  if (slot._args != null) return slot._result as R;
  slot._args = const [];
  return slot._result = fn();
}

R pureFunction1<R, A>(PureSlot slot, A a, R Function(A) fn) {
  if (slot._same1(a)) return slot._result as R;
  slot._args = [a];
  return slot._result = fn(a);
}

R pureFunction2<R, A, B>(PureSlot slot, A a, B b, R Function(A, B) fn) {
  final p = slot._args;
  if (p != null && looseIdentical(p[0], a) && looseIdentical(p[1], b)) return slot._result as R;
  slot._args = [a, b];
  return slot._result = fn(a, b);
}

R pureFunction3<R, A, B, C>(PureSlot slot, A a, B b, C c, R Function(A, B, C) fn) {
  final p = slot._args;
  if (p != null && looseIdentical(p[0], a) && looseIdentical(p[1], b) && looseIdentical(p[2], c)) {
    return slot._result as R;
  }
  slot._args = [a, b, c];
  return slot._result = fn(a, b, c);
}

R pureFunction4<R, A, B, C, D>(PureSlot slot, A a, B b, C c, D d, R Function(A, B, C, D) fn) {
  final p = slot._args;
  if (p != null &&
      looseIdentical(p[0], a) &&
      looseIdentical(p[1], b) &&
      looseIdentical(p[2], c) &&
      looseIdentical(p[3], d)) {
    return slot._result as R;
  }
  slot._args = [a, b, c, d];
  return slot._result = fn(a, b, c, d);
}

/// Any arity (Angular's `ɵɵpureFunctionV`); arguments lose static types.
R pureFunctionV<R>(PureSlot slot, List<Object?> args, R Function(List<Object?> args) fn) {
  final p = slot._args;
  if (p != null && p.length == args.length) {
    var same = true;
    for (var i = 0; i < args.length; i++) {
      if (!looseIdentical(p[i], args[i])) {
        same = false;
        break;
      }
    }
    if (same) return slot._result as R;
  }
  slot._args = args;
  return slot._result = fn(args);
}

/// Pure function of any arity (Angular's `ɵɵpureFunctionV`).
final class PureV<R> {
  PureV(this._fn);
  final R Function(List<Object?> args) _fn;
  List<Object?>? _args;
  late R _r;

  R call(List<Object?> args) {
    final prev = _args;
    if (prev != null && prev.length == args.length) {
      var same = true;
      for (var i = 0; i < args.length; i++) {
        if (!looseIdentical(prev[i], args[i])) {
          same = false;
          break;
        }
      }
      if (same) return _r;
    }
    _args = args;
    return _r = _fn(args);
  }
}

// ---------------------------------------------------------------------------
// Two-way bindings
// ---------------------------------------------------------------------------

/// Port of `ɵɵtwoWayProperty`'s unwrapping: a writable signal bound with
/// `[(x)]="sig"` passes its value.
Object? twoWayValue(Object? value) => value is WritableSignal<Object?> ? value() : value;

/// Casts [value] to the type its context expects: generated code writes
/// `instance.x = ngx.typedValue(value)` and inference picks `T` from the
/// assignment, parameter or return type, keeping generated code valid under
/// `strict-casts`. Without a context type `T` is `dynamic`.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
T typedValue<T>(Object? value) {
  // With dart2wasm, an integer (of JavaScript, e.g. a property of a custom
  // element) is not a `double`.
  if (const bool.fromEnvironment('dart.tool.dart2wasm') && value is int && value is! T) return value.toDouble() as T;
  return value as T;
}

/// [instance] typed by [factory], the factory that created it (a generic
/// component's type constructor result): generated views keep the instance
/// with its inferred type arguments.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
T typedInstance<T>(Object? instance, T Function() factory) => instance as T;

/// Port of `ɵɵtwoWayBindingSet`: writes [value] into [target] when it is a
/// writable signal and returns true; otherwise generated code assigns.
bool twoWaySet(Object? target, Object? value) {
  if (target is WritableSignal<Object?>) {
    (target as WritableSignal<dynamic>).set(value);
    return true;
  }
  return false;
}

/// The write of a two-way binding to a template local, which is read-only:
/// the local must be a writable signal.
void twoWayLocalSet(WritableSignal<Object?> target, Object? value) =>
    (target as WritableSignal<dynamic>).set(value);

/// The value of a two-way binding to a template local (see
/// [twoWayLocalSet]).
T twoWayLocal<T>(WritableSignal<T> target) => target();

// ---------------------------------------------------------------------------
// Listeners
// ---------------------------------------------------------------------------

/// DOM listeners whose handler returns `false` prevent the default action
/// (Angular's `wrapListenerIn_markDirtyAndPreventDefault` + renderer).
void preventDefaultIfFalse(DomEvent event, dynamic Function() handler) {
  final Object? result = handler();
  if (identical(result, false)) event.preventDefault();
}

/// The output of a declaration that does not tell whether it is an [OutputRef]
/// or a [Stream]: Dart chooses the extension, so that the handler gets the type
/// of the event (see [View.listenOutput]).
///
/// The receiver is the type parameter itself, which makes this extension more
/// specific than [StreamOutputSource]: a class that is both is an [OutputRef].
extension RefOutputSource<T extends OutputRef<Object?>> on T {
  RefOutput<T> get ngxOutput => RefOutput<T>(this);
}

/// See [RefOutputSource].
extension StreamOutputSource<E> on Stream<E> {
  StreamOutput<E> get ngxOutput => StreamOutput<E>(this);
}

/// See [RefOutputSource].
extension type RefOutput<T extends OutputRef<Object?>>(T source) {}

/// The listeners of a [RefOutput], with the type of its events.
extension ListenRefOutput<E> on RefOutput<OutputRef<E>> {
  void listen(View view, Object element, String outputName, void Function(E event) handler) =>
      view.listenOutput<E>(source, element, outputName, handler);

  /// See [View.listenAsOutput].
  void listenAs(View view, Object element, String eventName, dynamic Function(E event) handler) =>
      view.listenAsOutput<E>(source, element, eventName, handler);
}

/// See [RefOutputSource].
extension type StreamOutput<E>(Stream<E> source) {
  void listen(View view, Object element, String outputName, void Function(E event) handler) =>
      view.addCleanup(source.listen(view.outputListener<E>(element, outputName, handler)).cancel);

  /// See [View.listenAsStream].
  void listenAs(View view, Object element, String eventName, dynamic Function(E event) handler) =>
      view.listenAsStream<E>(source, element, eventName, handler);
}

// ---------------------------------------------------------------------------
// Template contexts
// ---------------------------------------------------------------------------

/// Reads a `let-x="name"` variable from an `<ng-template>` context: Angular
/// contexts are objects (e.g. `NgForOfContext`) or object literals (maps in
/// Dart, e.g. `[ngTemplateOutletContext]="{$implicit: x}"`).
///
/// Templates whose structural directive declares a context guard
/// (`ngTemplateContextGuard`) read their variables typed, through the guard;
/// this dynamic read is for the others (Angular types them `any`).
Object? contextRead(Object? context, String name, Object? Function(dynamic context) read) {
  if (context == null) return null;
  if (context is Map<Object?, Object?>) return context[name];
  return read(context);
}

// ---------------------------------------------------------------------------
// Styling
// ---------------------------------------------------------------------------

final RegExp _whitespace = RegExp(r'\s+');

/// Splits a class string into class names.
Iterable<String> classNames(String s) sync* {
  for (final c in s.trim().split(_whitespace)) {
    if (c.isNotEmpty) yield c;
  }
}

/// Class bindings of one element, merged with Angular's precedence:
/// `[class.x]` over `[class]` over the static `class` attribute. Used when an
/// element has a `[class]` map binding; plain `[class.x]` bindings on
/// elements without one update the DOM directly.
final class ClassStyling {
  ClassStyling(this._renderer, this._element, String staticClasses)
      : _static = _renderer is StylingLayer ? const {} : classNames(staticClasses).toSet() {
    for (final name in _static) {
      _applied[name] = true;
    }
  }

  final Renderer _renderer;
  final Object _element;
  final Set<String> _static;

  /// The classes written to the element (true) or removed from it.
  final Map<String, bool> _applied = {};
  Object? _map = unset;
  final Map<String, bool> _props = {};

  /// `[class]="value"`: a string, an iterable of class names or a map of
  /// class names to truthy values.
  void setMap(Object? value) {
    if (!bindingUpdated(_map, value)) return;
    _map = value;
    _applyMap(value);
  }

  /// `[class.name]="value"`.
  void setProp(String name, bool value) {
    if (!bindingUpdated(_props[name] ?? unset, value, name)) return;
    _props[name] = value;
    _apply(name, value);
    _applied[name] = value;
  }

  void _apply(String name, bool on) {
    final previous = _applied[name];
    if (previous == on) return;
    if (on) {
      _renderer.addClass(_element, name);
    } else if (previous != null || _renderer is StylingLayer) {
      _renderer.removeClass(_element, name);
    }
  }

  void _applyMap(Object? map) {
    final desired = <String, bool>{for (final name in _static) name: true};
    if (map is String) {
      for (final name in classNames(map)) {
        desired[name] = true;
      }
    } else if (map is Map<Object?, Object?>) {
      map.forEach((k, v) {
        final name = _className(k);
        if (name != null) desired[name] = _truthy(v);
      });
    } else if (map is Iterable<Object?>) {
      for (final c in map) {
        final name = _className(c);
        if (name != null) desired[name] = true;
      }
    } else if (map != null) {
      for (final name in classNames(map.toString())) {
        desired[name] = true;
      }
    }
    desired.addAll(_props);
    final renderer = _renderer;
    _applied.forEach((name, on) {
      if (desired.containsKey(name)) return;
      if (renderer is StylingLayer) {
        renderer.unsetClass(name);
      } else if (on) {
        renderer.removeClass(_element, name);
      }
    });
    desired.forEach(_apply);
    _applied
      ..clear()
      ..addAll(desired);
  }

  /// A class of a `[class]` list or map: Angular's `classKeyValueArraySet`
  /// takes any value as a string, and ignores those that are not a class.
  static String? _className(Object? value) {
    final name = value is String ? value : value.toString();
    return name.isEmpty || name.contains(_whitespace) ? null : name;
  }
}

/// Style bindings of one element, merged like [ClassStyling]:
/// `[style.x]` over `[style]` over the static `style` attribute.
final class StyleStyling {
  StyleStyling(this._renderer, this._element, String staticStyle)
      : _static = _renderer is StylingLayer ? const {} : parseStyle(staticStyle) {
    _applied.addAll(_static);
  }

  final Renderer _renderer;
  final Object _element;
  final Map<String, String> _static;

  /// The styles written to the element, or removed from it (null).
  final Map<String, String?> _applied = {};
  Object? _map = unset;
  final Map<String, String?> _props = {};

  /// `[style]="value"`: a `a: b; c: d` string or a map of property to value.
  void setMap(Object? value) {
    if (!bindingUpdated(_map, value)) return;
    _map = value;
    _applyMap(unwrapSafeValue(value));
  }

  /// `[style.name.unit]="value"`; null removes the property.
  void setProp(String name, Object? value, [String? unit]) {
    final v = styleValue(value, unit);
    if (!bindingUpdated(_props.containsKey(name) ? _props[name] : unset, v, name)) return;
    _props[name] = v;
    _apply(name, v);
    _applied[name] = v;
  }

  void _apply(String name, String? v) {
    final known = _applied.containsKey(name);
    if (known && _applied[name] == v) return;
    if (v != null) {
      setStyleProperty(_renderer, _element, name, v);
    } else if (known || _renderer is StylingLayer) {
      removeStyleProperty(_renderer, _element, name);
    }
  }

  void _applyMap(Object? map) {
    final desired = <String, String?>{..._static};
    if (map is String) {
      desired.addAll(parseStyle(map));
    } else if (map is Map<Object?, Object?>) {
      map.forEach((k, v) {
        if (k is String) desired[k] = styleValue(v, null);
      });
    }
    desired.addAll(_props);
    final renderer = _renderer;
    _applied.forEach((name, v) {
      if (desired.containsKey(name)) return;
      if (renderer is StylingLayer) {
        renderer.unsetStyle(name);
      } else if (v != null) {
        removeStyleProperty(renderer, _element, name);
      }
    });
    desired.forEach(_apply);
    _applied
      ..clear()
      ..addAll(desired);
  }
}

/// Port of `ɵɵstyleProp`'s value normalization: null and blank values remove
/// the property; [unit] is appended to other values.
String? styleValue(Object? value, String? unit) {
  if (value == null) return null;
  final s = value is String ? value : unwrapSafeValue(value).toString();
  if (s.isEmpty || s.trim().isEmpty) return null;
  return unit == null ? s : '$s$unit';
}

/// Sets a style property honoring `!important` and CSS custom properties
/// (Angular's `RendererStyleFlags2.Important` / `DashCase`).
void setStyleProperty(Renderer renderer, Object element, String name, String value) {
  var flags = 0;
  var v = value;
  if (v.endsWith('!important')) {
    v = v.substring(0, v.length - '!important'.length).trimRight();
    flags |= RendererStyleFlags.important;
  }
  if (name.startsWith('--')) flags |= RendererStyleFlags.dashCase;
  renderer.setStyle(element, name, v, flags);
}

void removeStyleProperty(Renderer renderer, Object element, String name) {
  renderer.removeStyle(element, name, name.startsWith('--') ? RendererStyleFlags.dashCase : 0);
}

/// Port of Angular's `parseStyle` (styling/style_parser.ts): splits a
/// `style` attribute value into properties, honoring quotes and parens.
Map<String, String> parseStyle(String text) {
  final out = <String, String>{};
  var i = 0;
  final n = text.length;
  while (i < n) {
    // Property name.
    while (i < n && _isWs(text.codeUnitAt(i))) {
      i++;
    }
    final nameStart = i;
    while (i < n && text.codeUnitAt(i) != 0x3A /* : */ && text.codeUnitAt(i) != 0x3B /* ; */) {
      i++;
    }
    final name = text.substring(nameStart, i).trim();
    if (i >= n || text.codeUnitAt(i) == 0x3B) {
      i++;
      continue;
    }
    i++; // ':'
    final valueStart = i;
    var parens = 0;
    int? quote;
    while (i < n) {
      final c = text.codeUnitAt(i);
      if (quote != null) {
        if (c == 0x5C /* \ */) {
          i += 2;
          continue;
        }
        if (c == quote) quote = null;
      } else if (c == 0x22 || c == 0x27) {
        quote = c;
      } else if (c == 0x28) {
        parens++;
      } else if (c == 0x29) {
        if (parens > 0) parens--;
      } else if (c == 0x3B && parens == 0) {
        break;
      }
      i++;
    }
    final value = text.substring(valueStart, i > n ? n : i).trim();
    if (name.isNotEmpty) out[_isCustomProperty(name) ? name : name.toLowerCase()] = value;
    i++; // ';'
  }
  return out;
}

bool _isCustomProperty(String name) => name.startsWith('--');

bool _isWs(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

bool _truthy(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

// ---------------------------------------------------------------------------
// Element bindings
// ---------------------------------------------------------------------------

/// Port of `ɵɵattribute`: null removes the attribute, other values are
/// stringified.
void setAttributeValue(Renderer renderer, Object element, String name, Object? value, [String? namespace]) {
  if (value == null) {
    renderer.removeAttribute(element, name, namespace);
  } else if (value is String) {
    renderer.setAttribute(element, name, value, namespace);
  } else {
    renderer.setTrustedAttribute(element, name, value, namespace);
  }
}

/// The value of a `[class]` or `[style]` binding to an input of a directive,
/// which gets the static classes or styles of the element too (Angular's
/// `checkStylingMap`, `concatStringsWithSpace`).
String withStaticStyling(String before, Object? value) {
  final after = value == null || value == false ? '' : '$value';
  return after.isEmpty ? before : '$before $after';
}

/// Port of `ɵɵstyleProp` for elements without a `[style]` map binding.
void applyStyleProp(Renderer renderer, Object element, String name, Object? value, [String? unit]) {
  final v = styleValue(value, unit);
  if (v == null) {
    removeStyleProperty(renderer, element, name);
  } else {
    setStyleProperty(renderer, element, name, v);
  }
}

/// Re-projection (`<ng-content>` inside content projected into another
/// component): adds [nodes] to [slot]. Returns false when there was nothing
/// to project.
bool addProjected(List<Object> slot, List<Object>? nodes) {
  if (nodes == null) return false;
  slot.addAll(nodes);
  return true;
}
