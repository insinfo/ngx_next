/// `package:ngx_next/common.dart`: Angular's `@angular/common`.
///
/// The classic directives (`NgIf`, `NgForOf`, `NgSwitch`, `NgClass`,
/// `NgStyle`, `NgTemplateOutlet`, `NgComponentOutlet`, `NgPlural`), the
/// common pipes, [CommonModule] (usable in a component's `imports`),
/// locale-aware formatting and the location services.
///
/// The built-in control flow (`@if`, `@for`, `@switch`) needs no import;
/// these directives are for templates written in the classic `*ngIf` /
/// `*ngFor` style.
library;

export 'src/common/common.dart';
export 'src/common/location/location.dart' hide LocationUrlChangeListeners;
export 'src/common/location/location_strategy.dart';
export 'src/common/location/platform_location.dart';
export 'src/common/location/viewport_scroller.dart';
export 'src/common/navigation/platform_navigation.dart' hide navigationUnset, registerPlatformNavigation;
