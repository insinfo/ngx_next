/// AngularDart compatibility: `package:ngforms/ngforms.dart` (ngforms 5.0.0-dev.3) on ngx_next.
///
/// This module is used for handling user input, by defining and building a
/// [ControlGroup] that consists of [Control] objects, and mapping them onto
/// the DOM. [Control] objects can then be used to read information from the
/// form DOM elements.
///
/// AngularDart's forms model and directives (`ngControl`, `[ngFormModel]`,
/// `[ngFormControl]`, `ngControlGroup`, `[(ngModel)]`, `formDirectives`),
/// ported as their own model: they are independent of ngx_next's Angular
/// forms (`package:ngx_next/forms.dart`). Code written for package:ngforms only
/// needs its imports rewritten to `package:ngx_next/compat/ngforms/`.
library;

export '../../src/compat/forms/ngforms.dart';
