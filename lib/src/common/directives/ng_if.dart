// Port of angular/packages/common/src/directives/ng_if.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show NonNullInTemplate, TemplateRef, ViewContainerRef;
import '../../core/view/view.dart' show EmbeddedViewRef;
import '../util/js.dart';

/// A structural directive that conditionally includes a template based on
/// the value of an expression coerced to Boolean (JS truthiness). When the
/// expression evaluates to true, Angular renders the template provided in a
/// `then` clause, and when false or null, Angular renders the template
/// provided in an optional `else` clause. The default template for the
/// `else` clause is blank.
///
/// Template references are accepted as `TemplateRef<Object?>`: the context
/// given to them is always an [NgIfContext]`<T>`.
@Directive(selector: '[ngIf]')
class NgIf<T> {
  NgIf()
      : _viewContainer = inject<ViewContainerRef>(ViewContainerRef),
        _thenTemplateRef = inject<TemplateRef<Object?>>(TemplateRef);

  final ViewContainerRef _viewContainer;
  final NgIfContext<T> _context = NgIfContext<T>();
  TemplateRef<Object?>? _thenTemplateRef;
  TemplateRef<Object?>? _elseTemplateRef;
  EmbeddedViewRef<Object?>? _thenViewRef;
  EmbeddedViewRef<Object?>? _elseViewRef;

  /// The Boolean expression to evaluate as the condition for showing a
  /// template.
  @Input()
  set ngIf(T condition) {
    _context.$implicit = _context.ngIf = condition;
    _updateView();
  }

  /// A template to show if the condition expression evaluates to true.
  ///
  /// (Angular's dev-mode `assertTemplate` check — NG02020 — is enforced by
  /// the parameter type.)
  @Input()
  set ngIfThen(TemplateRef<Object?>? templateRef) {
    _thenTemplateRef = templateRef;
    _thenViewRef = null; // clear previous view if any.
    _updateView();
  }

  /// A template to show if the condition expression evaluates to false.
  @Input()
  set ngIfElse(TemplateRef<Object?>? templateRef) {
    _elseTemplateRef = templateRef;
    _elseViewRef = null; // clear previous view if any.
    _updateView();
  }

  /// Assert the correct type of the expression bound to the `ngIf` input
  /// within the template.
  ///
  /// The presence of this static field is a signal to the template type
  /// checking of the ngx compiler that when the `NgIf` structural directive
  /// renders its template, the type of the expression bound to `ngIf` should
  /// be narrowed in some way. For `NgIf`, the binding expression itself is
  /// used to narrow its type: references it makes non-null are read with `!`
  /// in the template (`*ngIf="user"` → `user.name`).
  static const ngTemplateGuard_ngIf = 'binding';

  /// Asserts the correct type of the context for the template that `NgIf`
  /// will render (Angular's `ctx is NgIfContext<Exclude<T, ...>>`).
  ///
  /// The presence of this method is a signal to the template type checking
  /// of the ngx compiler that the `NgIf` structural directive renders its
  /// template with a specific context type; generated views read the
  /// template's variables from its result, the `NonNullInTemplate` members
  /// non-null.
  static NgIfContext<T> ngTemplateContextGuard<T>(NgIf<T> dir, Object? ctx) => ctx as NgIfContext<T>;

  void _updateView() {
    if (jsTruthy(_context.$implicit)) {
      if (_thenViewRef == null) {
        _viewContainer.clear();
        _elseViewRef = null;
        final then = _thenTemplateRef;
        if (then != null) {
          _thenViewRef = _viewContainer.createEmbeddedView<Object?>(then, _context);
        }
      }
    } else {
      if (_elseViewRef == null) {
        _viewContainer.clear();
        _thenViewRef = null;
        final otherwise = _elseTemplateRef;
        if (otherwise != null) {
          _elseViewRef = _viewContainer.createEmbeddedView<Object?>(otherwise, _context);
        }
      }
    }
  }
}

/// The context for templates rendered by [NgIf].
///
/// Angular initializes both fields with `null!`; they are nullable here and
/// hold the last value bound to `ngIf`. The template `NgIf` renders sees
/// them non-null ([NonNullInTemplate]): it only renders while the value is
/// truthy.
class NgIfContext<T> {
  /// The value of the `ngIf` expression (`*ngIf="expr; let v"`).
  NonNullInTemplate<T>? $implicit;

  /// The value of the `ngIf` expression (`*ngIf="expr as v"`).
  NonNullInTemplate<T>? ngIf;
}
