/// Components as custom elements (port of `@angular/elements`), for the
/// browser:
///
/// ```dart
/// final app = await createApplication();
/// final popup = createCustomElement(PopupNgDef, injector: app.injector);
/// defineCustomElement('my-popup', popup);
/// ```
library;

export 'src/elements/create_custom_element.dart';
export 'src/elements/element_strategy.dart';
export 'src/elements/component_element_strategy.dart' show ComponentNgElementStrategy, ComponentNgElementStrategyFactory;
