// AngularDart core directives (ngdart 8.0.0-dev.4
// lib/src/common/directives.dart, directives/ng_switch.dart,
// directives/ng_template_outlet.dart): the `coreDirectives` list, and the
// directives whose AngularDart API differs from Angular's (`NgSwitchWhen`,
// `NgTemplateOutlet`). `NgClass`, `NgFor`, `NgIf`, `NgStyle`, `NgSwitch`
// and `NgSwitchDefault` are the ngx_next directives, with the same selectors
// and inputs.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../common/directives/ng_class.dart' show NgClass;
import '../../common/directives/ng_for_of.dart' show NgFor;
import '../../common/directives/ng_if.dart' show NgIf;
import '../../common/directives/ng_style.dart' show NgStyle;
import '../../common/directives/ng_switch.dart' show NgSwitch, NgSwitchCase, NgSwitchDefault;
import '../../core/di/injector.dart' show inject;
import '../../core/metadata.dart';
import '../../core/view/control_flow.dart' as core show ViewContainerRef;
import 'linker.dart';

export '../../common/directives/ng_class.dart' show NgClass;
export '../../common/directives/ng_for_of.dart' show NgFor;
export '../../common/directives/ng_if.dart' show NgIf;
export '../../common/directives/ng_style.dart' show NgStyle;
export '../../common/directives/ng_switch.dart' show NgSwitch, NgSwitchDefault;

/// Renders its template when its value equals the value of the enclosing
/// `[ngSwitch]` (ngdart `NgSwitchWhen`, Angular's `NgSwitchCase`): as in
/// ngdart, the value is that of `ngSwitchWhen` or of `ngSwitchCase`.
@Directive(selector: '[ngSwitchWhen],[ngSwitchCase]')
class NgSwitchWhen extends NgSwitchCase implements DoCheck {
  NgSwitchWhen();

  /// The value matched against the `[ngSwitch]` value.
  @Input()
  set ngSwitchWhen(Object? value) => ngSwitchCase = value;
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
