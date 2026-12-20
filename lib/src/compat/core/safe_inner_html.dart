// AngularDart `SafeInnerHtmlDirective` (ngdart 8.0.0-dev.4
// lib/src/security/safe_inner_html.dart).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/di/injector.dart' show inject;
import '../../core/metadata.dart';
import '../../core/render/renderer.dart' show Renderer;
import '../../core/view/view.dart' show ElementRef;
import '../../core/sanitization/bypass.dart' show SafeHtml, unwrapSafeValue;

/// Sets the content of an element _without_ sanitizing the HTML. It takes
/// the `SafeHtml` of `DomSanitizationService.bypassSecurityTrustHtml`, so
/// that reviews can find where the sanitization is bypassed:
///
/// ```html
/// <div [safeInnerHtml]="trustedHtml"></div>
/// ```
///
/// All the elements are allowed, so only trusted sources may be used.
@Directive(selector: '[safeInnerHtml]')
class SafeInnerHtmlDirective {
  final Object _element = inject<ElementRef<Object>>(ElementRef).nativeElement;
  final Renderer _renderer = inject<Renderer>(Renderer);

  @Input()
  set safeInnerHtml(Object? value) {
    if (value != null && value is! SafeHtml) throw UnsupportedError('SafeHtml required (got $value)');
    _renderer.setProperty(_element, 'innerHTML', value == null ? '' : unwrapSafeValue(value));
  }
}
