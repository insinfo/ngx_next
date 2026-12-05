// Port of angular/packages/common/src/directives/ng_component_outlet.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show ViewContainerRef;
import '../../core/view/view.dart' show ComponentDef, ComponentRef;
import '../util/js.dart';

/// Instantiates a single component and inserts its host view into the
/// current view. `NgComponentOutlet` provides a declarative approach for
/// dynamic component creation.
///
/// `NgComponentOutlet` requires a component definition ([ComponentDef], the
/// ngx counterpart of a component `Type`); if a falsy value is set the view
/// will clear and any existing component will be destroyed.
///
/// [T] must be exactly the component type of the definitions bound to it
/// (see the TODO below).
// TODO(core): `ComponentRef.create<C>` reads the contravariant function
// fields of `ComponentDef<C>` (`template`, `setInput`), so a
// `ComponentDef<Child>` passed as `ComponentDef<Object?>` fails with a
// TypeError. Core needs a method on `ComponentDef` that creates the
// `ComponentRef` with its own type argument; until then the outlet creates
// the component with [T].
@Directive(selector: '[ngComponentOutlet]', exportAs: 'ngComponentOutlet')
class NgComponentOutlet<T> implements OnChanges, DoCheck, OnDestroy {
  NgComponentOutlet() : _viewContainerRef = inject<ViewContainerRef>(ViewContainerRef);

  /// Component definition of the component that should be rendered in the
  /// view. If null, the view is cleared.
  @Input()
  ComponentDef<T>? ngComponentOutlet;

  @Input()
  Map<String, Object?>? ngComponentOutletInputs;

  @Input()
  Injector? ngComponentOutletInjector;

  // TODO(core): ViewContainerRef.createComponent has no `environmentInjector`
  // option; this input is accepted but cannot be forwarded yet.
  @Input()
  EnvironmentInjector? ngComponentOutletEnvironmentInjector;

  @Input()
  List<List<Object>>? ngComponentOutletContent;

  // TODO(ngmodule): ngx_next has no NgModules (`createNgModule`); setting this
  // input throws an UnsupportedError.
  @Input()
  Object? ngComponentOutletNgModule;

  final ViewContainerRef _viewContainerRef;
  ComponentRef<T>? _componentRef;

  /// A helper data structure that allows us to track inputs that were part
  /// of the ngComponentOutletInputs expression. Tracking inputs is necessary
  /// for proper removal of ones that are no longer used.
  final Map<String, bool> _inputsUsed = <String, bool>{};

  // Angular's `ComponentRef.setInput` skips values that are `Object.is` the
  // previous one; ngx_next's always marks the view dirty, so the check is
  // done here.
  // TODO(core): move the previous-value check into ComponentRef.setInput.
  final Map<String, Object?> _previousInputValues = <String, Object?>{};

  /// Gets the instance of the currently-rendered component. Will be null if
  /// no component has been rendered.
  T? get componentInstance => _componentRef?.instance;

  bool _needToReCreateNgModuleInstance(Map<String, SimpleChange> changes) =>
      changes['ngComponentOutletNgModule'] != null;

  bool _needToReCreateComponentInstance(Map<String, SimpleChange> changes) =>
      changes['ngComponentOutlet'] != null ||
      changes['ngComponentOutletContent'] != null ||
      changes['ngComponentOutletInjector'] != null ||
      changes['ngComponentOutletEnvironmentInjector'] != null ||
      _needToReCreateNgModuleInstance(changes);

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (_needToReCreateComponentInstance(changes)) {
      _viewContainerRef.clear();
      _inputsUsed.clear();
      _previousInputValues.clear();
      _componentRef = null;

      final def = ngComponentOutlet;
      if (def != null) {
        // TODO(core): Angular falls back to `ViewContainerRef.parentInjector`
        // (the injector of the host's parent); ngx_next's ViewContainerRef
        // only exposes the injector of its host.
        final injector = ngComponentOutletInjector ?? _viewContainerRef.injector;

        if (_needToReCreateNgModuleInstance(changes) && ngComponentOutletNgModule != null) {
          throw UnsupportedError('ngComponentOutletNgModule: NgModules are not supported by ngx_next');
        }

        _componentRef = _viewContainerRef.createComponent<T>(
          def,
          injector: injector,
          projectableNodes: ngComponentOutletContent,
        );
      }
    }
  }

  @override
  void ngDoCheck() {
    final componentRef = _componentRef;
    if (componentRef != null) {
      final inputs = ngComponentOutletInputs;
      if (inputs != null) {
        for (final inputName in inputs.keys) {
          _inputsUsed[inputName] = true;
        }
      }

      _applyInputStateDiff(componentRef);
    }
  }

  @override
  void ngOnDestroy() {
    // Angular destroys the NgModuleRef created for
    // `ngComponentOutletNgModule` here (see the TODO(ngmodule) above).
  }

  void _applyInputStateDiff(ComponentRef<Object?> componentRef) {
    // Entries can't be removed from a Dart map while iterating it (JS `Map`
    // allows it): removed inputs are collected and deleted afterwards.
    List<String>? unused;
    _inputsUsed.forEach((inputName, touched) {
      if (!touched) {
        _setInput(componentRef, inputName, null);
        (unused ??= <String>[]).add(inputName);
      } else {
        _setInput(componentRef, inputName, ngComponentOutletInputs![inputName]);
        _inputsUsed[inputName] = false;
      }
    });
    if (unused != null) {
      for (final name in unused!) {
        _inputsUsed.remove(name);
      }
    }
  }

  void _setInput(ComponentRef<Object?> componentRef, String name, Object? value) {
    final previous = _previousInputValues;
    if (previous.containsKey(name) && jsObjectIs(previous[name], value)) return;
    previous[name] = value;
    componentRef.setInput(name, value);
  }
}
