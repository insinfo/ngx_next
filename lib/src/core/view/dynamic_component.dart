// Components created outside a template, with their host directives, extra
// directives and bindings. Port of angular/packages/core/src/render3/
// component_ref.ts (`ComponentFactory.create`), dynamic_bindings.ts and
// features/host_directives_feature.ts (`resolveHostDirectives`).
//
// Templates apply host directives statically (the ngx compiler resolves
// them); here they are resolved from the definitions.
import 'dart:async' show Stream;

import '../authoring.dart' show OutputRef;
import '../debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import '../di/chained_injector.dart';
import '../di/injector.dart';
import '../di/node_providers.dart';
import '../metadata.dart' show ViewEncapsulation;
import '../render/renderer.dart';
import '../sanitization/sanitization.dart' show SanitizationDomAdapter, assertNotScriptHostElement;
import '../signals/api.dart' show WritableSignal;
import '../signals/primitives/graph.dart' show setActiveConsumer;
import 'change_detection_scheduler.dart';
import 'control.dart';
import 'control_flow.dart';
import 'host_renderers.dart' show ElementStyling;
import 'view.dart';

/// A binding of a dynamically created component or of one of its directives
/// (see [inputBinding], [outputBinding] and [twoWayBinding]).
sealed class Binding {
  const Binding();
}

final class _InputBinding extends Binding {
  const _InputBinding(this.name, this.value);
  final String name;
  final Object? Function() value;
}

final class _OutputBinding extends Binding {
  const _OutputBinding(this.name, this.listener);
  final String name;
  final void Function(Object? event) listener;
}

final class _TwoWayBinding extends Binding {
  const _TwoWayBinding(this.input, this.output);
  final _InputBinding input;
  final _OutputBinding output;
}

/// Creates an input binding.
///
/// [publicName] is the public name of the input to bind to and [value] a
/// callback returning its current value (a signal, for example), read by
/// change detection.
///
/// ```dart
/// final value = signal('');
/// createComponent(MyDialogNgDef,
///     environmentInjector: injector, bindings: [inputBinding('value', value.call)]);
/// ```
///
/// A binding named `formField` also connects the control directive of the host
/// element (the `FormField` of signal forms) to the component, when it is a
/// custom form control.
Binding inputBinding(String publicName, Object? Function() value) => _InputBinding(publicName, value);

/// Creates an output binding: [listener] is called with the events of the
/// output with the public name [eventName].
Binding outputBinding<T>(String eventName, void Function(T event) listener) =>
    _OutputBinding(eventName, (event) => listener(event as T));

/// Creates a two-way binding between the input [publicName] (and its
/// `<publicName>Change` output) and the signal [value].
Binding twoWayBinding<T>(String publicName, WritableSignal<T> value) => _TwoWayBinding(
    _InputBinding(publicName, value.call), _OutputBinding('${publicName}Change', (event) => value.set(event as T)));

/// A directive to apply to a dynamically created component, with its
/// bindings (Angular's `DirectiveWithBindings`).
class DirectiveWithBindings {
  const DirectiveWithBindings(this.directive, [this.bindings = const []]);

  final DirectiveDef<Object?> directive;
  final List<Binding> bindings;
}

/// Creates a component outside a template. The caller attaches its
/// [ComponentRef.rootView] (to the application, with
/// `ApplicationRef.attachView`) for change detection to reach it.
///
/// The component is created on [hostElement] (an element or a selector), or
/// on a new element named after its selector. It resolves tokens from
/// [elementInjector], then from [environmentInjector].
///
/// [directives] are applied to the host element after the component:
/// directive definitions or [DirectiveWithBindings]. [onError] intercepts the
/// errors thrown while the component is checked.
ComponentRef<C> createComponent<C>(
  ComponentDef<C> component, {
  required EnvironmentInjector environmentInjector,
  Object? hostElement,
  Injector? elementInjector,
  List<List<Object>>? projectableNodes,
  List<Object> directives = const [],
  List<Binding> bindings = const [],
  ViewErrorCallback? onError,
}) {
  final renderer = environmentInjector.get<Renderer>(Renderer);
  final ref = createDynamicComponent(
    component,
    renderer: renderer,
    hostElement: hostElement == null ? createHostElement(renderer, component) : renderer.selectRootElement(hostElement, preserveContent: usesShadowDom(component)),
    parentInjector: ChainedInjector(elementInjector ?? Injector.nullInjector, environmentInjector),
    errorHandler: environmentInjector.get<ErrorHandler?>(ErrorHandler, optional: true),
    scheduler: environmentInjector.get<ChangeDetectionScheduler?>(ChangeDetectionScheduler, optional: true),
    projectableNodes: projectableNodes,
    directives: directives,
    bindings: bindings,
  );
  if (onError != null) ref.rootView!.onError = onError;
  return ref;
}

/// Whether the content of the host element of [def] is not replaced by its
/// view (Angular's `preserveContent` of `locateHostElement`).
bool usesShadowDom(ComponentDef<Object?> def) =>
    def.encapsulation == ViewEncapsulation.shadowDom ||
    def.encapsulation == ViewEncapsulation.experimentalIsolatedShadowDom;

final RegExp _selectorTag = RegExp(r'^[a-zA-Z][\w-]*');
final RegExp _selectorPart =
    RegExp(r'''\.([\w-]+)|\[([^\]=\s]+)(?:=(?:"([^"]*)"|'([^']*)'|([^\]]*)))?\]|:not\([^)]*\)''');

/// The host element of a dynamically created component: named after the first
/// selector of [def] (`div` without an element name), with the attributes and
/// classes it requires (`extractAttrsAndClassesFromSelector`). It is created
/// in the namespace of [parent], the element it will be inserted into.
Object createHostElement(Renderer renderer, ComponentDef<Object?> def, {Object? parent}) {
  final selector = def.selector.split(',').first.trim();
  final tag = (_selectorTag.stringMatch(selector) ?? 'div').toLowerCase();
  // Created by the default renderer: the element does not get the
  // encapsulation attributes of another component.
  final creator = renderer.createRenderer(null, null);
  final host = creator.createElement(
      tag,
      tag == 'svg'
          ? 'svg'
          : tag == 'math'
              ? 'math'
              : parent == null
                  ? null
                  : renderer.childNamespace(parent));
  for (final m in _selectorPart.allMatches(selector)) {
    if (m[1] != null) creator.addClass(host, m[1]!);
    if (m[2] != null) creator.setAttribute(host, m[2]!, m[3] ?? m[4] ?? m[5] ?? '');
  }
  return host;
}

/// Creates [def] on [hostElement] under its own root view, with its host
/// directives: bootstrapped components, `ViewContainerRef.createComponent`,
/// [createComponent] and test fixtures.
ComponentRef<C> createDynamicComponent<C>(
  ComponentDef<C> def, {
  required Renderer renderer,
  required Object hostElement,
  required Injector parentInjector,
  View? parentView,
  List<List<Object>>? projectableNodes,
  ErrorHandler? errorHandler,
  ChangeDetectionScheduler? scheduler,
  List<Object> directives = const [],
  List<Binding> bindings = const [],
}) {
  ComponentRef<C> create() => _createDynamicComponent(def,
      renderer: renderer,
      hostElement: hostElement,
      parentInjector: parentInjector,
      parentView: parentView,
      projectableNodes: projectableNodes,
      errorHandler: errorHandler,
      scheduler: scheduler,
      directives: directives,
      bindings: bindings);
  if (!ngDevModeEnabled || !profilerEnabled) return create();
  profiler(ProfilerEvent.dynamicComponentStart);
  ComponentRef<C>? ref;
  try {
    return ref = create();
  } finally {
    profiler(ProfilerEvent.dynamicComponentEnd, ref);
  }
}

ComponentRef<C> _createDynamicComponent<C>(
  ComponentDef<C> def, {
  required Renderer renderer,
  required Object hostElement,
  required Injector parentInjector,
  required View? parentView,
  required List<List<Object>>? projectableNodes,
  required ErrorHandler? errorHandler,
  required ChangeDetectionScheduler? scheduler,
  required List<Object> directives,
  required List<Binding> bindings,
}) {
  assertNotScriptHostElement(
      hostElement, parentInjector.get<SanitizationDomAdapter?>(SanitizationDomAdapter, optional: true));
  if (def.hostDirectives.isEmpty && directives.isEmpty && bindings.isEmpty) {
    return def.create(
        renderer: renderer,
        hostElement: hostElement,
        parentInjector: parentInjector,
        parentView: parentView,
        projectableNodes: projectableNodes,
        errorHandler: errorHandler,
        scheduler: scheduler,
        createRootView: (ref) => ComponentHostView(ref, parentView));
  }
  final applied = _resolveDirectives(def, directives);
  final all = [...applied.ofComponent, ...applied.others];
  NodeProviders? providers;
  if (all.any((d) => d.def.providers != null)) {
    providers = NodeProviders.resolve(
      viewProviders: def.viewProviders?.call(),
      hostDirectiveProviders: [for (final d in applied.ofComponent) d.def.providers?.call()],
      componentProviders: def.providers?.call(),
      directiveProviders: [for (final d in applied.others) d.def.providers?.call()],
    );
  }
  // Several host bindings may bind the same classes and styles.
  final styling = all.isEmpty ? null : ElementStyling(renderer, hostElement, '', '');
  late final _DynamicHostView view;
  final ref = def.create(
    renderer: renderer,
    hostElement: hostElement,
    parentInjector: parentInjector,
    parentView: parentView,
    errorHandler: errorHandler,
    scheduler: scheduler,
    deferView: true,
    nodeProviders: providers,
    styling: styling,
    createRootView: (ref) => view = _DynamicHostView(ref, parentView, applied.ofComponent, applied.others),
    registerDirectives: (injector) {
      for (final d in all) {
        injector.registerDirectiveFactory(d.def.type, d.def.factory, d.def);
      }
      for (final d in applied.ofComponent) {
        d.ref = d.def.addTo(view, injector.directive<Object?>(d.def.type), hostElement, styling, ofComponent: true);
      }
    },
  );
  ref.dynamicDirectives = all;
  for (final d in applied.others) {
    d.ref = d.def.addTo(view, ref.injector.directive<Object?>(d.def.type), hostElement, styling, ofComponent: false);
  }

  final componentTarget = _Target(ref, null, applied.groups.first);
  final targets = [
    componentTarget,
    for (var i = 0; i < directives.length; i++)
      _Target(ref, all.firstWhere((x) => identical(x.def, _definitionOf(directives[i]))), applied.groups[i + 1]),
  ];
  for (final b in bindings) {
    view._bind(b, componentTarget);
  }
  for (var i = 0; i < directives.length; i++) {
    final d = directives[i];
    if (d is! DirectiveWithBindings || d.bindings.isEmpty) continue;
    for (final b in d.bindings) {
      view._bind(b, targets[i + 1]);
    }
  }
  if (view._inputs.any((i) => i.binding.name == _formFieldInput)) view._createControl(targets, all);
  ref.renderView(projectableNodes);
  return ref;
}

const String _formFieldInput = 'formField';

Object _definitionOf(Object directive) => directive is DirectiveWithBindings ? directive.directive : directive;

class _AppliedDirectives {
  /// The host directives of the component, applied before it.
  final List<DynamicDirective> ofComponent = [];

  /// The host directives of the other directives, then these directives.
  final List<DynamicDirective> others = [];

  /// The host directives of the component, then of each other directive.
  final List<List<DynamicDirective>> groups = [];
}

/// The exposed names of a host directive while its hosts are merged:
/// public name → exposed name.
class _Exposed {
  final Map<String, String> inputs = {};
  final Map<String, String> outputs = {};

  static Map<String, List<String>> byAlias(Map<String, String> names) {
    final out = <String, List<String>>{};
    names.forEach((public, alias) => (out[alias] ??= []).add(public));
    return out;
  }
}

/// Port of `resolveHostDirectives` for a component and the [directives]
/// (definitions or [DirectiveWithBindings]) given with it.
_AppliedDirectives _resolveDirectives(ComponentDef<Object?> component, List<Object> directives) {
  final matches = <DirectiveDef<Object?>>[];
  for (final d in directives) {
    final def = switch (d) {
      DirectiveWithBindings(:final directive) => directive,
      DirectiveDef<Object?>() => d,
      _ => throw ArgumentError('NG0916: $d is not a directive definition.'),
    };
    if (ngDevModeEnabled && matches.any((m) => identical(m, def))) {
      throw StateError('NG0309: Directive ${def.type} matches multiple times on the same element. '
          'Directives can only match an element once.');
    }
    matches.add(def);
  }
  final exposed = Map<DirectiveDef<Object?>, _Exposed>.identity();
  void merge(DirectiveDef<Object?> def, String kind, Map<String, String> into, Map<String, String> names) {
    names.forEach((public, alias) {
      final existing = into.putIfAbsent(public, () => alias);
      if (ngDevModeEnabled && existing != alias) {
        throw StateError('NG0312: ${kind == 'input' ? 'Input' : 'Output'} "$public" from ${def.type} is exposed under '
            'the following conflicting names: "$existing" and "$alias". An $kind can only be exposed under a single name.');
      }
    });
  }

  void find(List<HostDirectiveDef> hostDirectives, List<DirectiveDef<Object?>> out) {
    for (final h in hostDirectives) {
      // Host directives come before their host, which can override them.
      find(h.directive.hostDirectives, out);
      var names = exposed[h.directive];
      if (names == null) {
        if (matches.any((m) => identical(m, h.directive))) continue;
        names = exposed[h.directive] = _Exposed();
        out.add(h.directive);
      }
      merge(h.directive, 'input', names.inputs, h.inputs);
      merge(h.directive, 'output', names.outputs, h.outputs);
    }
  }

  final groups = <List<DirectiveDef<Object?>>>[];
  for (final hosts in [component.hostDirectives, for (final m in matches) m.hostDirectives]) {
    final group = <DirectiveDef<Object?>>[];
    find(hosts, group);
    groups.add(group);
  }
  final out = _AppliedDirectives();
  for (final group in groups) {
    out.groups.add([
      for (final def in group)
        DynamicDirective(def, _Exposed.byAlias(exposed[def]!.inputs), _Exposed.byAlias(exposed[def]!.outputs)),
    ]);
  }
  out.ofComponent.addAll(out.groups.first);
  for (final group in out.groups.skip(1)) {
    out.others.addAll(group);
  }
  for (final m in matches) {
    out.others.add(DynamicDirective(m, null, null));
  }
  return out;
}

/// What the bindings of the component, or of a directive given with it,
/// apply to: the component ([directive] is null) or the directive, and the
/// host directives it applies.
class _Target {
  _Target(this.component, this.directive, this.hostDirectives);
  final ComponentRef<Object?> component;
  final DynamicDirective? directive;
  final List<DynamicDirective> hostDirectives;

  Type get type => directive?.def.type ?? component.def.type;

  Object? get instance => directive == null ? component.instance : directive!.ref.instance;

  /// Whether the component or the directive itself has the input.
  bool hasOwnInput(String name) => directive?.hasInput(name) ?? component.def.inputs.containsKey(name);

  bool hasInput(String name) => hostDirectives.any((d) => d.hasInput(name)) || hasOwnInput(name);

  /// Whether it has the model [name], itself or not (`hostDirectives`).
  bool hasOwnModel(String name) =>
      hasOwnInput(name) &&
      (directive?.hasOutput('${name}Change') ?? component.def.outputs.containsKey('${name}Change'));
  bool hasHostModel(String name) => hostDirectives.any((d) => d.hasInput(name) && d.hasOutput('${name}Change'));

  void writeInput(String name, Object? previous, Object? value) {
    for (final d in hostDirectives) {
      d.writeInput(name, previous, value);
    }
    final directive = this.directive;
    if (directive != null) {
      directive.writeInput(name, previous, value);
    } else {
      component.writeBoundInput(name, previous, value);
    }
  }

  List<Object> outputs(String name) => [
        for (final d in hostDirectives) ...d.outputs(name),
        ...directive != null
            ? directive!.outputs(name)
            : [if (component.def.outputs.containsKey(name)) component.readOutput(name)],
      ].nonNulls.toList();
}

/// The [ControlDirectiveHost] of the host element of a component created
/// outside a template (Angular's `ControlDirectiveHostImpl` and
/// `initializeControlFirstCreatePass`).
final class _DynamicControlHost implements ControlDirectiveHost {
  _DynamicControlHost(this._view, this._targets, this._directives, this._control, ControlDirective control) {
    final passThrough = control.controlPassThroughInput;
    hasPassThrough = passThrough != null && _targets.where((t) => t.hasOwnInput(passThrough)).length > 1;
    if (hasPassThrough) return;
    // The first directive with a `value` (else `checked`) model, its own or
    // one exposed by a directive it hosts.
    for (final target in _targets) {
      for (final name in _models) {
        if (target.hasOwnModel(name)) {
          _custom = target;
          _model = name;
          return;
        }
      }
    }
    for (final name in _models) {
      for (final target in _targets) {
        if (target.hasHostModel(name)) {
          _custom = target;
          _model = name;
          return;
        }
      }
    }
  }

  static const _models = ['value', 'checked'];

  final _DynamicHostView _view;
  final List<_Target> _targets;
  final List<DynamicDirective> _directives;
  final DynamicDirective _control;
  _Target? _custom;
  String _model = '';

  /// The values written by [setInputOnDirectives], by directive and input.
  // TODO(forms): `DirectiveDef` has no `readInput`: the write predicate of a
  // directive input sees the last value written here or bound, or null, not
  // the default value of the input.
  final Map<(Object, String), Object?> _written = {};

  ComponentRef<Object?> get _ref => _view.ref;

  _Target get _customOrThrow => _custom ?? (throw StateError('$descriptor has no custom form control.'));

  @override
  late final bool hasPassThrough;

  @override
  String get descriptor => ngDevModeEnabled
      ? 'Component ${_ref.def.debugInfo?.className ?? _ref.def.type}'
      : '<${_ref.renderer.elementHandle(nativeElement).tagName.toLowerCase()}>';

  @override
  Object? get customControl => _custom?.instance;

  @override
  Object get nativeElement => _ref.hostElement;

  void _listen(String outputName, void Function(Object? event) listener) {
    for (final output in _customOrThrow.outputs(outputName)) {
      _view.listenAnyOutput(output, nativeElement, outputName, listener);
    }
  }

  @override
  void listenToCustomControlModel(void Function(Object? value) listener) {
    _customOrThrow;
    _listen('${_model}Change', listener);
  }

  @override
  void listenToCustomControlOutput(String outputName, void Function() listener) => _listen(outputName, (_) => listener());

  @override
  void setCustomControlModelInput(Object? value) {
    final custom = _customOrThrow;
    final consumer = setActiveConsumer(null);
    try {
      final previous = _previous(custom, _model);
      _written[(custom, _model)] = value;
      custom.writeInput(_model, previous, value);
      _ref.markInputChanged();
    } finally {
      setActiveConsumer(consumer);
    }
  }

  @override
  bool customControlHasInput(String inputName) => _custom?.hasInput(inputName) ?? false;

  Object? _previous(Object target, String name) => _written.containsKey((target, name)) ? _written[(target, name)] : unset;

  @override
  bool setInputOnDirectives(String inputName, Object? value,
      [bool Function(Object? currentValue, Object directive)? writePredicate]) {
    var wasSet = false;
    final consumer = setActiveConsumer(null);
    try {
      if (_ref.def.inputs.containsKey(inputName) &&
          (writePredicate == null || writePredicate(_ref.readInput(inputName), _ref.instance as Object))) {
        final previous = _previous(_ref, inputName);
        _written[(_ref, inputName)] = value;
        _ref.writeBoundInput(inputName, previous, value);
        _ref.markInputChanged();
        wasSet = true;
      }
      for (final d in _directives) {
        if (identical(d, _control) || !d.hasInput(inputName)) continue;
        if (writePredicate != null && !writePredicate(_boundValue(d, inputName), d.ref.instance as Object)) continue;
        final previous = _previous(d, inputName);
        _written[(d, inputName)] = value;
        d.writeInput(inputName, previous, value);
        wasSet = true;
      }
    } finally {
      setActiveConsumer(consumer);
    }
    return wasSet;
  }

  Object? _boundValue(DynamicDirective d, String name) {
    for (final input in _view._inputs) {
      if (input.binding.name == name && (identical(input.target.directive, d) || input.target.hostDirectives.contains(d))) {
        return identical(input.previous, unset) ? null : input.previous;
      }
    }
    return _written[(d, name)];
  }
}

class _BoundInput {
  _BoundInput(this.target, this.binding);
  final _Target target;
  final _InputBinding binding;
  Object? previous = unset;
}

/// The root view of a component created with directives or bindings
/// (Angular's root template): it updates the input bindings, then runs the
/// hooks of the directives in application order.
final class _DynamicHostView extends ComponentHostView {
  _DynamicHostView(super.ref, super.parent, this._ofComponent, this._others);

  final List<DynamicDirective> _ofComponent;
  final List<DynamicDirective> _others;
  final List<_BoundInput> _inputs = [];
  ControlDirective? _control;

  /// Angular gives the root view a template when there are bindings.
  @override
  bool get hasTemplate => _inputs.isNotEmpty;

  _DynamicControlHost? _controlHost;

  /// Connects the first control directive of the host element, if any
  /// (Angular's `controlCreateInternal`).
  void _createControl(List<_Target> targets, List<DynamicDirective> directives) {
    for (final d in directives) {
      final instance = d.ref.instance;
      if (instance is ControlDirective) {
        _control = instance;
        instance.ngControlCreate(_controlHost = _DynamicControlHost(this, targets, directives, d, instance));
        return;
      }
    }
  }

  void _bind(Binding binding, _Target target) {
    switch (binding) {
      case _InputBinding():
        _bindInput(binding, target);
      case _OutputBinding():
        _bindOutput(binding, target);
      case _TwoWayBinding(:final input, :final output):
        _bindInput(input, target);
        _bindOutput(output, target);
    }
  }

  void _bindInput(_InputBinding binding, _Target target) {
    if (ngDevModeEnabled && !target.hasInput(binding.name)) {
      throw StateError('NG0315: ${target.type} does not have an input with a public name of "${binding.name}".');
    }
    ref.hasInputBindings = true;
    _inputs.add(_BoundInput(target, binding));
  }

  void _bindOutput(_OutputBinding binding, _Target target) {
    final outputs = target.outputs(binding.name);
    if (ngDevModeEnabled && outputs.isEmpty) {
      throw StateError('NG0316: ${target.type} does not have an output with a public name of "${binding.name}".');
    }
    for (final output in outputs) {
      listenAnyOutput(output, ref.hostElement, binding.name, binding.listener);
    }
  }

  @override
  void updateView() {
    for (final input in _inputs) {
      final value = input.binding.value();
      if (bindingUpdated(input.previous, value)) {
        final consumer = setActiveConsumer(null);
        try {
          input.target.writeInput(input.binding.name, input.previous, value);
        } finally {
          setActiveConsumer(consumer);
        }
        ref.markInputChanged();
        input.previous = value;
      }
      if (input.binding.name == _formFieldInput && controlUpdatesEnabled) _control?.ngControlUpdate(_controlHost!);
    }
    for (final d in _ofComponent) {
      d.ref.ngDoCheckHooks();
    }
    super.updateView();
    for (final d in _others) {
      d.ref.ngDoCheckHooks();
    }
  }
}

/// Subscribes [handler] to [output], an `OutputRef` or a `Stream`, for the
/// lifetime of the view.
extension DynamicOutputs on View {
  void listenAnyOutput(Object output, Object element, String name, void Function(Object? event) handler) {
    switch (output) {
      case OutputRef<Object?>():
        listenOutput<Object?>(output, element, name, handler);
      case Stream<Object?>():
        final subscription = output.listen(outputListener<Object?>(element, name, handler));
        addCleanup(() {
          subscription.cancel();
        });
      default:
        throw ArgumentError('$output is not an output.');
    }
  }
}
