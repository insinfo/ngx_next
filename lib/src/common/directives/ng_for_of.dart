// Port of angular/packages/common/src/directives/ng_for_of.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show TemplateRef, ViewContainerRef;
import '../../core/view/view.dart' show EmbeddedViewRef, ViewRef, ngDevModeEnabled;
import '../differs/iterable_differs.dart';
import '../errors.dart';
import '../util/js.dart';

/// The context for templates rendered by [NgForOf].
class NgForOfContext<T, U extends Iterable<T>> {
  NgForOfContext(this.$implicit, this.ngForOf, this.index, this.count);

  /// The value of the individual items in the iterable.
  T $implicit;

  /// The value of the iterable expression. Useful when the expression is
  /// more complex then a property access, for example when using the async
  /// pipe (`userStreams | async`).
  U ngForOf;

  /// The index of the current item in the iterable.
  int index;

  /// The length of the iterable.
  int count;

  /// True when the item is the first item in the iterable.
  bool get first => index == 0;

  /// True when the item is the last item in the iterable.
  bool get last => index == count - 1;

  /// True when the item has an even index in the iterable.
  bool get even => index % 2 == 0;

  /// True when the item has an odd index in the iterable.
  bool get odd => !even;
}

/// A structural directive that renders a template for each item in a
/// collection.
///
/// The template given through `ngForTemplate` (or the host `<ng-template>`)
/// is accepted as `TemplateRef<Object?>`; its context is always an
/// [NgForOfContext]`<T, U>`.
@Directive(selector: '[ngFor][ngForOf]')
class NgForOf<T, U extends Iterable<T>> implements DoCheck {
  NgForOf()
      : _viewContainer = inject<ViewContainerRef>(ViewContainerRef),
        _template = inject<TemplateRef<Object?>>(TemplateRef),
        _differs = injectIterableDiffers();

  final ViewContainerRef _viewContainer;
  TemplateRef<Object?> _template;
  final IterableDiffers _differs;

  U? _ngForOf;
  bool _ngForOfDirty = true;
  IterableDiffer<T>? _differ;
  TrackByFunction<T>? _trackByFn;

  /// The value of the iterable expression, which can be used as a template
  /// input variable.
  @Input()
  set ngForOf(U? ngForOf) {
    _ngForOf = ngForOf;
    _ngForOfDirty = true;
  }

  /// Specifies a custom `TrackByFunction` to compute the identity of items
  /// in an iterable.
  ///
  /// (Angular's dev-mode "trackBy must be a function" warning is enforced
  /// by the parameter type.)
  @Input()
  set ngForTrackBy(TrackByFunction<T>? fn) {
    _trackByFn = fn;
  }

  TrackByFunction<T>? get ngForTrackBy => _trackByFn;

  /// A reference to the template that is stamped out for each item in the
  /// iterable.
  @Input()
  set ngForTemplate(TemplateRef<Object?>? value) {
    if (value != null) _template = value;
  }

  /// Asserts the correct type of the context for the template that `NgForOf`
  /// will render.
  ///
  /// The presence of this method is a signal to the template type checking
  /// of the ngx compiler that the `NgForOf` structural directive renders its
  /// template with a specific context type: generated views read the
  /// template's variables (`let item`, `let i = index`) from its result,
  /// typed by the type arguments inferred from `[ngForOf]`.
  static NgForOfContext<T, U> ngTemplateContextGuard<T, U extends Iterable<T>>(NgForOf<T, U> dir, Object? ctx) =>
      ctx as NgForOfContext<T, U>;

  /// Applies the changes when needed.
  @override
  void ngDoCheck() {
    if (_ngForOfDirty) {
      _ngForOfDirty = false;
      final value = _ngForOf;
      if (_differ == null && value != null) {
        if (ngDevModeEnabled) {
          try {
            _differ = _differs.find(value).create<T>(ngForTrackBy);
          } catch (_) {
            var errorMessage = "Cannot find a differ supporting object '${jsToString(value)}' of type '"
                "${_getTypeName(value)}'. NgFor only supports binding to Iterables, such as Arrays.";
            if (jsTypeOf(value) == 'object') {
              errorMessage += ' Did you mean to use the keyvalue pipe?';
            }
            throw RuntimeError(RuntimeErrorCode.ngForMissingDiffer, errorMessage);
          }
        } else {
          _differ = _differs.find(value).create<T>(ngForTrackBy);
        }
      }
    }
    final differ = _differ;
    if (differ != null) {
      final changes = differ.diff(_ngForOf);
      if (changes != null) _applyChanges(changes);
    }
  }

  void _applyChanges(IterableChanges<T> changes) {
    final viewContainer = _viewContainer;
    changes.forEachOperation((item, adjustedPreviousIndex, currentIndex) {
      if (item.previousIndex == null) {
        viewContainer.createEmbeddedView<Object?>(
          _template,
          NgForOfContext<T, U>(item.item, _ngForOf as U, -1, -1),
          index: currentIndex,
        );
      } else if (currentIndex == null) {
        viewContainer.remove(adjustedPreviousIndex);
      } else if (adjustedPreviousIndex != null) {
        final view = viewContainer.get(adjustedPreviousIndex)!;
        viewContainer.move(view, currentIndex);
        _applyViewChange<T, U>(view, item);
      }
    });

    for (var i = 0, ilen = viewContainer.length; i < ilen; i++) {
      final context = _contextOf<T, U>(viewContainer.get(i)!);
      context.index = i;
      context.count = ilen;
      context.ngForOf = _ngForOf as U;
    }

    changes.forEachIdentityChange((record) {
      final viewRef = viewContainer.get(record.currentIndex!)!;
      _applyViewChange<T, U>(viewRef, record);
    });
  }
}

/// Angular exports `NgForOf` under the `NgFor` alias as well.
typedef NgFor<T, U extends Iterable<T>> = NgForOf<T, U>;

NgForOfContext<T, U> _contextOf<T, U extends Iterable<T>>(ViewRef view) =>
    (view as EmbeddedViewRef<Object?>).context as NgForOfContext<T, U>;

void _applyViewChange<T, U extends Iterable<T>>(ViewRef view, IterableChangeRecord<T> record) {
  _contextOf<T, U>(view).$implicit = record.item;
}

/// `type['name'] || typeof type`.
String _getTypeName(Object? type) {
  if (type is Map) {
    final name = type['name'];
    if (jsTruthy(name)) return jsToString(name);
  }
  return jsTypeOf(type);
}
