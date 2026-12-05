// Port of angular/packages/common/src/directives/ng_switch.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show TemplateRef, ViewContainerRef;
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import '../util/js.dart';

/// Creates/destroys the view of a case template in its container.
///
/// Case templates have no context: they are created with a `null` context.
class SwitchView {
  SwitchView(this._viewContainerRef, this._templateRef);

  final ViewContainerRef _viewContainerRef;
  final TemplateRef<Object?> _templateRef;
  bool _created = false;

  void create() {
    _created = true;
    _viewContainerRef.createEmbeddedView<Object?>(_templateRef, null);
  }

  void destroy() {
    _created = false;
    _viewContainerRef.clear();
  }

  void enforceState(bool created) {
    if (created && !_created) {
      create();
    } else if (!created && _created) {
      destroy();
    }
  }
}

/// The `[ngSwitch]` directive on a container specifies an expression to
/// match against. The expressions to match are provided by `ngSwitchCase`
/// directives on views within the container.
///
/// - Every view that matches is rendered.
/// - If there are no matches, a view with the `ngSwitchDefault` directive is
///   rendered.
/// - Elements within the `[NgSwitch]` statement but outside of any
///   `NgSwitchCase` or `ngSwitchDefault` directive are preserved at the
///   location.
///
/// Values are matched with JS strict equality (`===`).
@Directive(selector: '[ngSwitch]')
class NgSwitch {
  final List<SwitchView> _defaultViews = <SwitchView>[];
  bool _defaultUsed = false;
  int _caseCount = 0;
  int _lastCaseCheckIndex = 0;
  bool _lastCasesMatched = false;
  Object? _ngSwitch;

  @Input()
  set ngSwitch(Object? newValue) {
    _ngSwitch = newValue;
    if (_caseCount == 0) {
      _updateDefaultCases(true);
    }
  }

  int _addCase() => _caseCount++;

  void _addDefault(SwitchView view) => _defaultViews.add(view);

  bool _matchCase(Object? value) {
    final matched = jsStrictEquals(value, _ngSwitch);
    _lastCasesMatched = _lastCasesMatched || matched;
    _lastCaseCheckIndex++;
    if (_lastCaseCheckIndex == _caseCount) {
      _updateDefaultCases(!_lastCasesMatched);
      _lastCaseCheckIndex = 0;
      _lastCasesMatched = false;
    }
    return matched;
  }

  void _updateDefaultCases(bool useDefault) {
    if (_defaultViews.isNotEmpty && useDefault != _defaultUsed) {
      _defaultUsed = useDefault;
      for (final defaultView in _defaultViews) {
        defaultView.enforceState(useDefault);
      }
    }
  }
}

/// Provides a switch case expression to match against an enclosing
/// `ngSwitch` expression. When the expressions match, the given
/// `NgSwitchCase` template is rendered. If multiple match expressions match
/// the switch expression value, all of them are displayed.
@Directive(selector: '[ngSwitchCase]')
class NgSwitchCase implements DoCheck {
  NgSwitchCase() : _ngSwitch = inject<NgSwitch?>(NgSwitch, optional: true, host: true) {
    if (ngDevModeEnabled && _ngSwitch == null) {
      _throwNgSwitchProviderNotFoundError('ngSwitchCase', 'NgSwitchCase');
    }
    // Angular dereferences the (null in production) parent unconditionally.
    _ngSwitch!._addCase();
    _view = SwitchView(inject<ViewContainerRef>(ViewContainerRef), inject<TemplateRef<Object?>>(TemplateRef));
  }

  final NgSwitch? _ngSwitch;
  late final SwitchView _view;

  /// Stores the HTML template to be selected on match.
  @Input()
  Object? ngSwitchCase;

  /// Performs case matching. For internal use only.
  @override
  void ngDoCheck() {
    _view.enforceState(_ngSwitch!._matchCase(ngSwitchCase));
  }
}

/// Creates a view that is rendered when no `NgSwitchCase` expressions match
/// the `NgSwitch` expression. This statement should be the final case in an
/// `NgSwitch`.
@Directive(selector: '[ngSwitchDefault]')
class NgSwitchDefault {
  NgSwitchDefault() {
    final ngSwitch = inject<NgSwitch?>(NgSwitch, optional: true, host: true);
    if (ngDevModeEnabled && ngSwitch == null) {
      _throwNgSwitchProviderNotFoundError('ngSwitchDefault', 'NgSwitchDefault');
    }
    ngSwitch!._addDefault(
        SwitchView(inject<ViewContainerRef>(ViewContainerRef), inject<TemplateRef<Object?>>(TemplateRef)));
  }
}

Never _throwNgSwitchProviderNotFoundError(String attrName, String directiveName) {
  throw RuntimeError(
    RuntimeErrorCode.parentNgSwitchNotFound,
    'An element with the "$attrName" attribute '
    '(matching the "$directiveName" directive) must be located inside an element with the "ngSwitch" attribute '
    '(matching "NgSwitch" directive)',
  );
}
