// Port of angular/packages/common/src/directives/ng_plural.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' show TemplateRef, ViewContainerRef;
import '../i18n/localization.dart';
import '../util/js.dart';
import 'ng_switch.dart';

/// Adds / removes DOM sub-trees based on a numeric value. Tailored for
/// pluralization.
///
/// Displays DOM sub-trees that match the switch expression value, or failing
/// that, DOM sub-trees that match the switch expression's pluralization
/// category.
///
/// To use this directive you must provide a container element that sets the
/// `[ngPlural]` attribute to a switch expression. Inner elements with a
/// `[ngPluralCase]` will display based on their expression:
/// - if `[ngPluralCase]` is set to a value starting with `=`, it will only
///   display if the value matches the switch expression exactly,
/// - otherwise, the view will be treated as a "category match", and will
///   only display if exact value matches aren't found and the value maps to
///   its category for the defined locale.
@Directive(selector: '[ngPlural]')
class NgPlural {
  NgPlural() : _localization = injectNgLocalization();

  final NgLocalization _localization;
  SwitchView? _activeView;
  final Map<String, SwitchView> _caseViews = <String, SwitchView>{};

  @Input()
  set ngPlural(num value) {
    _updateView(value);
  }

  void addCase(String value, SwitchView switchView) {
    _caseViews[value] = switchView;
  }

  void _updateView(num switchValue) {
    _clearViews();

    final cases = _caseViews.keys;
    final key = getPluralCategory(switchValue, cases, _localization);
    _activateView(_caseViews[key]);
  }

  void _clearViews() {
    _activeView?.destroy();
  }

  void _activateView(SwitchView? view) {
    if (view != null) {
      _activeView = view;
      view.create();
    }
  }
}

/// Creates a view that will be added/removed from the parent [NgPlural] when
/// the given expression matches the plural expression according to CLDR
/// rules.
@Directive(selector: '[ngPluralCase]')
class NgPluralCase {
  NgPluralCase(@Attribute('ngPluralCase') this.value) {
    final template = inject<TemplateRef<Object?>>(TemplateRef);
    final viewContainer = inject<ViewContainerRef>(ViewContainerRef);
    final ngPlural = inject<NgPlural>(NgPlural, host: true);
    // `!isNaN(Number(value))`
    final isANumber = !jsToNumber(value).isNaN;
    ngPlural.addCase(isANumber ? '=${jsToString(value)}' : jsToString(value), SwitchView(viewContainer, template));
  }

  final String? value;
}
