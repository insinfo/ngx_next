// Port of angular/packages/common/src/directives/ng_template_outlet.ts.
import 'dart:collection';

import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show TemplateRef, TemplateView, ViewContainerRef;
import '../../core/view/view.dart' show EmbeddedViewRef, View;

/// Inserts an embedded view from a prepared `TemplateRef`.
///
/// You can attach a context object to the `EmbeddedViewRef` by setting
/// `[ngTemplateOutletContext]`. `[ngTemplateOutletContext]` should be an
/// object (a `Map` for templates using `let-` variables), the object's keys
/// will be available for binding by the local template `let` declarations.
/// Using the key `$implicit` in the context object will set its value as
/// default.
///
/// Context forwarding: Angular gives the view a `Proxy` that always reads
/// the current `ngTemplateOutletContext`, so swapping the context object
/// does not re-create the view. Here `Map` contexts (and a missing context)
/// are forwarded by a live `Map` view of the current context; any other
/// (typed) context object is handed to the view directly and swapped in
/// place when the input changes. Both keep the view alive, as in Angular.
@Directive(selector: '[ngTemplateOutlet]')
class NgTemplateOutlet<C> implements OnChanges {
  NgTemplateOutlet()
      : injector = getCurrentInjector()!,
        _viewContainerRef = inject<ViewContainerRef>(ViewContainerRef);

  EmbeddedViewRef<Object?>? _viewRef;
  _ContextForwardProxy? _proxy;

  /// A context object to attach to the `EmbeddedViewRef`.
  @Input()
  C? ngTemplateOutletContext;

  /// The template to render.
  @Input()
  TemplateRef<Object?>? ngTemplateOutlet;

  /// Injector to be used within the embedded view: an [Injector], or the
  /// string `'outlet'` to indicate that the injector should be inherited
  /// from the template outlet's location in the instantiated DOM.
  @Input()
  Object? ngTemplateOutletInjector;

  /// The node injector of the outlet (Angular's `inject(Injector)`).
  // TODO(core): NodeInjector does not resolve the `Injector` token to
  // itself; the current injector during construction is that node injector.
  final Injector injector;

  final ViewContainerRef _viewContainerRef;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (_shouldRecreateView(changes)) {
      final viewContainerRef = _viewContainerRef;

      final viewRef = _viewRef;
      if (viewRef != null) {
        viewContainerRef.remove(viewContainerRef.indexOf(viewRef));
      }

      // If there is no outlet, clear the destroyed view ref.
      final template = ngTemplateOutlet;
      if (template == null) {
        _viewRef = null;
        return;
      }

      // Create a context forward proxy that will always bind to the
      // user-specified context, without having to destroy and re-create
      // views whenever the context changes.
      final viewContext = _viewContextFor(ngTemplateOutletContext);
      _viewRef = viewContainerRef.createEmbeddedView<Object?>(template, viewContext, injector: _getInjector());
    } else if (changes.containsKey('ngTemplateOutletContext')) {
      final viewRef = _viewRef;
      if (viewRef is TemplateView<View, Object?>) {
        final viewContext = _viewContextFor(ngTemplateOutletContext);
        if (!identical(viewRef.context, viewContext)) viewRef.context = viewContext;
      }
    }
  }

  /// Gets the injector to use for the template outlet based on
  /// `ngTemplateOutletInjector`.
  // TODO(core): `TemplateRef.createEmbeddedView` ignores its injector
  // argument, so the injector is forwarded but has no effect yet.
  Injector? _getInjector() {
    final outletInjector = ngTemplateOutletInjector;
    if (outletInjector == 'outlet') return injector;
    return outletInjector as Injector?;
  }

  /// We need to re-create existing embedded view if either is true:
  /// - the outlet changed.
  /// - the injector changed.
  bool _shouldRecreateView(Map<String, SimpleChange> changes) =>
      changes['ngTemplateOutlet'] != null || changes['ngTemplateOutletInjector'] != null;

  Object? _viewContextFor(Object? context) {
    if (context == null || context is Map<Object?, Object?>) {
      return _proxy ??= _ContextForwardProxy(this);
    }
    return context;
  }
}

/// A `Map` that delegates every read and write to the current
/// `ngTemplateOutletContext` of its outlet (Angular's context forward
/// `Proxy`): reads yield null and writes fail when there is no context.
class _ContextForwardProxy extends MapBase<String, Object?> {
  _ContextForwardProxy(this._outlet);

  final NgTemplateOutlet<Object?> _outlet;

  Map<Object?, Object?>? get _target {
    final ctx = _outlet.ngTemplateOutletContext;
    return ctx is Map<Object?, Object?> ? ctx : null;
  }

  @override
  Object? operator [](Object? key) => _target?[key];

  @override
  void operator []=(String key, Object? value) {
    final target = _target;
    // A Proxy `set` trap returning false throws a TypeError in strict mode.
    if (target == null) throw StateError("Cannot set '$key': the template outlet has no context");
    target[key] = value;
  }

  @override
  Iterable<String> get keys => _target?.keys.cast<String>() ?? const <String>[];

  @override
  Object? remove(Object? key) => _target?.remove(key);

  @override
  void clear() => _target?.clear();

  @override
  bool containsKey(Object? key) => _target?.containsKey(key) ?? false;
}
