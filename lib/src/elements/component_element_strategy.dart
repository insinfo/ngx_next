// Port of angular/packages/elements/src/component-factory-strategy.ts.
import 'dart:async';

import 'package:web/web.dart' as web;

import '../core/application_ref.dart';
import '../core/di/injector.dart';
import '../core/view/change_detection_scheduler.dart' show NotificationSource;
import '../core/view/component_mirror.dart';
import '../core/view/dynamic_component.dart';
import '../core/view/view.dart';
import '../core/zone/ng_zone.dart' show NgZone;
import 'element_strategy.dart';
import 'utils.dart';

/// Time before the component of a removed element is destroyed, in case the
/// element is only being moved.
const Duration _destroyDelay = Duration(milliseconds: 10);

/// Creates [ComponentNgElementStrategy]s (the default strategies).
class ComponentNgElementStrategyFactory implements NgElementStrategyFactory {
  const ComponentNgElementStrategyFactory(this.component);
  final ComponentDef<Object?> component;

  @override
  NgElementStrategy create(Injector injector) => ComponentNgElementStrategy(component, injector);
}

/// Creates the component when the element is connected and destroys it a
/// moment after it is disconnected.
class ComponentNgElementStrategy implements NgElementStrategy {
  ComponentNgElementStrategy(this._component, this._injector)
      : _ngZone = _injector.get<NgZone>(NgZone),
        _appRef = _injector.get<ApplicationRef>(ApplicationRef);

  final ComponentDef<Object?> _component;
  final Injector _injector;
  final NgZone _ngZone;
  final ApplicationRef _appRef;

  final StreamController<NgElementStrategyEvent> _events =
      StreamController<NgElementStrategyEvent>.broadcast(sync: true);

  @override
  Stream<NgElementStrategyEvent> get events => _events.stream;

  ComponentRef<Object?>? _componentRef;

  /// The component, while there is one.
  ComponentRef<Object?>? get componentRef => _componentRef;

  Timer? _scheduledDestroy;

  /// The values set before the component is created.
  final Map<String, Object?> _initialInputValues = {};

  /// Property name → public name of the inputs.
  late final Map<String, String> _inputNames = {
    for (final i in _component.inputs.entries) i.value: i.key,
  };

  @override
  void connect(web.HTMLElement element) => _ngZone.run(() {
        final scheduled = _scheduledDestroy;
        if (scheduled != null) {
          // The element was moved.
          scheduled.cancel();
          _scheduledDestroy = null;
          return;
        }
        if (_componentRef == null) initializeComponent(element);
      });

  @override
  void disconnect() => _ngZone.run(() {
        if (_componentRef == null || _scheduledDestroy != null) return;
        _scheduledDestroy = Timer(_destroyDelay, () {
          _scheduledDestroy = null;
          _componentRef?.destroy();
          _componentRef = null;
        });
      });

  @override
  Object? getInputValue(String property) => _ngZone.run(() {
        final ref = _componentRef;
        return ref == null ? _initialInputValues[property] : ref.readInput(_inputNames[property]!);
      });

  @override
  void setInputValue(String property, Object? value, [Object? Function(Object? value)? transform]) {
    final ref = _componentRef;
    if (ref == null) {
      _initialInputValues[property] = value;
      return;
    }
    // The component applies the transform.
    _ngZone.run(() {
      if (!ref.setInputIfChanged(_inputNames[property]!, value)) return;
      // Checked even when the input is set during change detection, or when
      // the scheduler is otherwise disabled.
      markViewForRefresh(ref.rootView!);
      _appRef.scheduler.notify(NotificationSource.customElement);
    });
  }

  /// Creates the component on [element], projecting its child nodes.
  void initializeComponent(web.HTMLElement element) {
    final mirror = reflectComponentType(_component);
    final ref = _componentRef = createComponent<Object?>(
      _component,
      environmentInjector: _injector.get<EnvironmentInjector>(EnvironmentInjector),
      elementInjector: _injector is EnvironmentInjector ? null : _injector,
      hostElement: element,
      projectableNodes: extractProjectableNodes(element, mirror.ngContentSelectors),
    );
    _initialInputValues.forEach((property, value) => ref.setInput(_inputNames[property]!, value));
    _initialInputValues.clear();
    for (final output in mirror.outputs) {
      final name = output.templateName;
      ref.rootView!.listenAnyOutput(ref.readOutput(name)!, element, name, (value) {
        _events.add(NgElementStrategyEvent(name, value));
      });
    }
    _appRef.attachView(ref.rootView!);
    ref.rootView!.detectChanges();
  }
}
