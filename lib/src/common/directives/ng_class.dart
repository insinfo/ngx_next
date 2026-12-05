// Port of angular/packages/common/src/directives/ng_class.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ElementRef, ngDevModeEnabled;
import '../util/js.dart';

final RegExp _wsRegExp = RegExp(r'\s+');

const List<String> _emptyArray = <String>[];

class _CssClassState {
  _CssClassState(this.enabled);

  // Whether a class should be applied to the DOM.
  bool enabled;
  // Whether a state changed in this CD cycle.
  bool changed = true;
  // Whether a class was touched (present in the latest bindings) in this CD
  // cycle.
  bool touched = true;
}

/// Adds and removes CSS classes on an HTML element.
///
/// The CSS classes are updated as follows, depending on the type of the
/// expression evaluation:
/// - `String` - the CSS classes listed in the string (space delimited) are
///   added,
/// - `List`/`Set` (any `Iterable`) - the CSS classes declared as elements
///   are added,
/// - `Map` - keys are CSS classes that get added when the expression given
///   in the value evaluates to a truthy value (JS semantics), otherwise they
///   are removed.
@Directive(selector: '[ngClass]')
class NgClass implements DoCheck {
  NgClass()
      : _ngEl = inject<ElementRef<Object>>(ElementRef),
        _renderer = inject<Renderer>(Renderer);

  final ElementRef<Object> _ngEl;
  final Renderer _renderer;

  List<String> _initialClasses = _emptyArray;
  Object? _rawClass;

  final Map<Object?, _CssClassState> _stateMap = <Object?, _CssClassState>{};

  @Input('class')
  set klass(String? value) {
    _initialClasses = value != null ? jsTrim(value).split(_wsRegExp) : _emptyArray;
  }

  /// A `String`, `Iterable` of class names, `Map` of class name to
  /// condition, or null.
  @Input('ngClass')
  set ngClass(Object? value) {
    _rawClass = value is String ? jsTrim(value).split(_wsRegExp) : value;
  }

  // The NgClass directive uses the custom change detection algorithm for its
  // inputs. The custom algorithm is necessary since inputs are represented
  // as complex object or arrays that need to be deeply-compared.
  //
  // This algorithm is perf-sensitive since NgClass is used very frequently
  // and its poor performance might negatively impact runtime performance of
  // the entire change detection cycle. The design of this algorithm is
  // making sure that:
  // - there is no unnecessary DOM manipulation (CSS classes are added /
  //   removed from the DOM only when needed), even if references to bound
  //   objects change;
  // - there is no memory allocation if nothing changes (even relatively
  //   modest memory allocation during the change detection cycle can result
  //   in GC pauses for some of the CD cycles).
  //
  // The algorithm works by iterating over the set of bound classes, staring
  // with [class] binding and then going over [ngClass] binding. For each CSS
  // class name:
  // - check if it was seen before (this information is tracked in the state
  //   map) and if its value changed;
  // - mark it as "touched" - names that are not marked are not present in
  //   the latest set of binding and we can remove such class name from the
  //   internal data structures;
  //
  // After iteration over all the CSS class names we've got data structure
  // with all the information necessary to synchronize changes to the DOM -
  // it is enough to iterate over the state map, flush changes to the DOM and
  // reset internal data structures so those are ready for the next change
  // detection cycle.
  @override
  void ngDoCheck() {
    final initialClasses = _initialClasses;
    for (var i = 0; i < initialClasses.length; i++) {
      _updateState(initialClasses[i], true);
    }

    final rawClass = _rawClass;
    if (rawClass is Iterable<Object?>) {
      for (final klass in rawClass) {
        _updateState(klass, true);
      }
    } else if (rawClass is Map<Object?, Object?>) {
      rawClass.forEach((klass, enabled) => _updateState(klass, jsTruthy(enabled)));
    }

    _applyStateDiff();
  }

  void _updateState(Object? klass, bool nextEnabled) {
    final state = _stateMap[klass];
    if (state != null) {
      if (state.enabled != nextEnabled) {
        state.changed = true;
        state.enabled = nextEnabled;
      }
      state.touched = true;
    } else {
      _stateMap[klass] = _CssClassState(nextEnabled);
    }
  }

  void _applyStateDiff() {
    // A Dart map can't be modified while it is iterated (JS `Map` allows
    // deletion during iteration): stale keys are collected (allocating only
    // when something is removed) and deleted afterwards, which is
    // observably identical.
    List<Object?>? stale;
    _stateMap.forEach((klass, state) {
      if (state.changed) {
        _toggleClass(klass, state.enabled);
        state.changed = false;
      } else if (!state.touched) {
        if (state.enabled) _toggleClass(klass, false);
        (stale ??= <Object?>[]).add(klass);
      }
      state.touched = false;
    });
    if (stale != null) {
      for (final klass in stale!) {
        _stateMap.remove(klass);
      }
    }
  }

  void _toggleClass(Object? klass, bool enabled) {
    if (ngDevModeEnabled) {
      if (klass is! String) {
        throw ArgumentError('NgClass can only toggle CSS classes expressed as strings, got ${stringify(klass)}');
      }
    }
    final name = jsTrim(klass as String);
    if (name.isNotEmpty) {
      for (final k in name.split(_wsRegExp)) {
        if (enabled) {
          _renderer.addClass(_ngEl.nativeElement, k);
        } else {
          _renderer.removeClass(_ngEl.nativeElement, k);
        }
      }
    }
  }
}
