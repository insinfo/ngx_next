// AngularDart core directives (ngdart 8.0.0-dev.4
// lib/src/common/directives.dart, directives/ng_switch.dart,
// directives/ng_template_outlet.dart): the `coreDirectives` list, and the
// directives whose AngularDart API or behavior differs from Angular's
// (`NgClass`, `NgSwitch`, `NgSwitchWhen`, `NgSwitchDefault`, `NgTemplateOutlet`).
// `NgFor`, `NgIf` and `NgStyle` are the ngx_next directives, with the same
// selectors and inputs.
// TODO(compat): ngdart's NgFor takes a new `ngForTrackBy` function after the
// first items; this one ignores it.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../common/differs/default_iterable_differ.dart';
import '../../common/differs/default_keyvalue_differ.dart';
import '../../common/directives/ng_for_of.dart' show NgFor;
import '../../common/directives/ng_if.dart' show NgIf;
import '../../common/directives/ng_style.dart' show NgStyle;
import '../../core/di/injector.dart' show inject, OnDestroy;
import '../../core/metadata.dart';
import '../../core/render/renderer.dart' show Renderer;
import '../../core/view/control_flow.dart' as core show TemplateRef, ViewContainerRef;
import '../../core/view/view.dart' as view show ElementRef;
import '../../core/view/view.dart' show looseIdentical;
import 'linker.dart';

export '../../common/directives/ng_for_of.dart' show NgFor;
export '../../common/directives/ng_if.dart' show NgIf;
export '../../common/directives/ng_style.dart' show NgStyle;

/// Adds and removes classes (ngdart `NgClass`).
///
/// Unlike in Angular, a class removed from the value is removed from the
/// element, also when its `class` attribute has it, and the other classes are
/// not written again.
@Directive(selector: '[ngClass]')
class NgClass implements DoCheck, OnDestroy {
  NgClass()
      : _element = inject<view.ElementRef<Object>>(view.ElementRef).nativeElement,
        _renderer = inject<Renderer>(Renderer);

  static final RegExp _separator = RegExp(r'\s+');

  final Object _element;
  final Renderer _renderer;
  DefaultIterableDiffer<Object?>? _iterableDiffer;
  DefaultKeyValueDiffer<Object?, Object?>? _keyValueDiffer;
  List<String> _initialClasses = const [];
  Object? _rawClass;

  @Input('class')
  set initialClasses(String? value) {
    _applyInitialClasses(false);
    _initialClasses = value?.split(' ') ?? const [];
    _applyInitialClasses(true);
    _applyClasses(_rawClass, true);
  }

  @Input('ngClass')
  set rawClass(Object? value) {
    _cleanupClasses();
    _rawClass = value is String ? value.split(' ') : value;
    _iterableDiffer = null;
    _keyValueDiffer = null;
    switch (_rawClass) {
      case null:
      case Iterable<Object?>():
        if (_rawClass != null) _iterableDiffer = DefaultIterableDiffer<Object?>();
      default:
        _keyValueDiffer = DefaultKeyValueDiffer<Object?, Object?>();
    }
  }

  @override
  void ngDoCheck() {
    _iterableDiffer?.diff(_rawClass)
      ?..forEachAddedItem((record) => _toggleClass(record.item, true))
      ..forEachRemovedItem((record) => _toggleClass(record.item, false));
    _keyValueDiffer?.diff(_rawClass)
      ?..forEachAddedItem((record) => _toggleClass(record.key, record.currentValue))
      ..forEachChangedItem((record) => _toggleClass(record.key, record.currentValue))
      ..forEachRemovedItem((record) {
        if (record.previousValue != null) _toggleClass(record.key, false);
      });
  }

  @override
  void ngOnDestroy() => _cleanupClasses();

  void _cleanupClasses() {
    _applyClasses(_rawClass, false);
    _applyInitialClasses(true);
  }

  void _applyInitialClasses(bool enabled) {
    for (final className in _initialClasses) {
      _toggleClass(className, enabled);
    }
  }

  void _applyClasses(Object? classes, bool enabled) {
    switch (classes) {
      case Iterable<Object?>():
        for (final className in classes) {
          _toggleClass(className, enabled);
        }
      case Map<Object?, Object?>():
        classes.forEach((className, value) {
          if (value != null) _toggleClass(className, enabled);
        });
    }
  }

  void _toggleClass(Object? classes, Object? enabled) {
    for (final className in (classes as String).split(_separator)) {
      if (className.isEmpty) continue;
      if (enabled as bool) {
        _renderer.addClass(_element, className);
      } else {
        _renderer.removeClass(_element, className);
      }
    }
  }
}

const Object _whenDefault = Object();

class _SwitchView {
  _SwitchView(core.ViewContainerRef container, this._templateRef) : _container = ViewContainerRef(container);

  final ViewContainerRef _container;
  final TemplateRef _templateRef;

  void create() => _container.createEmbeddedView(_templateRef);
  void destroy() => _container.clear();
}

/// Renders the templates whose `ngSwitchWhen` or `ngSwitchCase` is its value,
/// or those with `ngSwitchDefault` when there are none (ngdart `NgSwitch`).
///
/// Unlike in Angular, a new value is looked up with `==` and `hashCode`, so
/// equal objects of a class that declares them match.
@Directive(selector: '[ngSwitch]')
class NgSwitch {
  Object? _switchValue;
  bool _useDefault = false;
  final Map<Object?, List<_SwitchView>> _valueViews = {};
  List<_SwitchView> _activeViews = [];

  @Input()
  set ngSwitch(Object? value) {
    var views = _valueViews[value];
    if (views != null) {
      _useDefault = false;
    } else {
      // The default views, if any, are already rendered.
      if (_useDefault) return;
      _useDefault = true;
      views = _valueViews[_whenDefault];
    }
    _emptyAllActiveViews();
    _activateViews(views);
    _switchValue = value;
  }

  void _onWhenValueChanged(Object? oldWhen, Object? newWhen, _SwitchView view) {
    _deregisterView(oldWhen, view);
    _registerView(newWhen, view);
    if (looseIdentical(oldWhen, _switchValue)) {
      view.destroy();
      _activeViews.remove(view);
    } else if (looseIdentical(newWhen, _switchValue)) {
      if (_useDefault) {
        _useDefault = false;
        _emptyAllActiveViews();
      }
      view.create();
      _activeViews.add(view);
    }
    // Switch to the default when there is no active view left.
    if (_activeViews.isEmpty && !_useDefault) {
      _useDefault = true;
      _activateViews(_valueViews[_whenDefault]);
    }
  }

  void _emptyAllActiveViews() {
    for (final view in _activeViews) {
      view.destroy();
    }
    _activeViews = [];
  }

  void _activateViews(List<_SwitchView>? views) {
    if (views == null) return;
    for (final view in views) {
      view.create();
    }
    _activeViews = views;
  }

  void _registerView(Object? value, _SwitchView view) => (_valueViews[value] ??= []).add(view);

  void _deregisterView(Object? value, _SwitchView view) {
    // `_whenDefault` marks a view that has no value yet.
    if (identical(value, _whenDefault)) return;
    final views = _valueViews[value]!;
    if (views.length == 1) {
      _valueViews.remove(value);
    } else {
      views.remove(view);
    }
  }
}

/// Renders its template when its value is that of the enclosing `[ngSwitch]`
/// (ngdart `NgSwitchWhen`, Angular's `NgSwitchCase`).
@Directive(selector: '[ngSwitchWhen],[ngSwitchCase]')
class NgSwitchWhen {
  NgSwitchWhen()
      : _switch = inject<NgSwitch>(NgSwitch, host: true),
        _view = _SwitchView(
            inject<core.ViewContainerRef>(core.ViewContainerRef), TemplateRef(inject<core.TemplateRef<dynamic>>(core.TemplateRef)));

  final NgSwitch _switch;
  final _SwitchView _view;
  Object? _value = _whenDefault;

  @Input()
  set ngSwitchCase(Object? value) => ngSwitchWhen = value;

  @Input()
  set ngSwitchWhen(Object? value) {
    if (looseIdentical(value, _value)) return;
    _switch._onWhenValueChanged(_value, value, _view);
    _value = value;
  }
}

/// Renders its template when no `ngSwitchWhen` of the enclosing `[ngSwitch]`
/// has its value (ngdart `NgSwitchDefault`).
@Directive(selector: '[ngSwitchDefault]')
class NgSwitchDefault {
  NgSwitchDefault() {
    inject<NgSwitch>(NgSwitch, host: true)._registerView(
        _whenDefault,
        _SwitchView(
            inject<core.ViewContainerRef>(core.ViewContainerRef), TemplateRef(inject<core.TemplateRef<dynamic>>(core.TemplateRef))));
  }
}

/// Inserts the view of a template (ngdart `NgTemplateOutlet`): its locals
/// come from `[ngTemplateOutletContext]` (a map of local names to values) or
/// `[ngTemplateOutletValue]` (the `$implicit` local), set on every check.
@Directive(selector: '[ngTemplateOutlet]')
class NgTemplateOutlet implements DoCheck {
  NgTemplateOutlet() : _viewContainerRef = ViewContainerRef(inject<core.ViewContainerRef>(core.ViewContainerRef));

  final ViewContainerRef _viewContainerRef;
  Map<String, Object?>? _context;
  EmbeddedViewRef? _insertedViewRef;

  @Input()
  set ngTemplateOutlet(TemplateRef? templateRef) {
    final inserted = _insertedViewRef;
    if (inserted != null) _viewContainerRef.remove(_viewContainerRef.indexOf(inserted));
    _insertedViewRef = templateRef == null ? null : _viewContainerRef.createEmbeddedView(templateRef);
  }

  @Input()
  set ngTemplateOutletContext(Map<String, Object?>? context) {
    _context = context;
  }

  @Input()
  set ngTemplateOutletValue(Object? value) {
    _context = {r'$implicit': value};
  }

  @override
  void ngDoCheck() {
    final inserted = _insertedViewRef;
    if (inserted == null) return;
    // ngdart sets the locals on every check: they are change detected again
    // where they are bound.
    _context?.forEach(inserted.setLocal);
  }
}

/// The AngularDart core directives (ngdart `coreDirectives`).
const coreDirectives = [
  NgClass,
  NgFor,
  NgIf,
  NgTemplateOutlet,
  NgStyle,
  NgSwitch,
  NgSwitchWhen,
  NgSwitchDefault,
];
