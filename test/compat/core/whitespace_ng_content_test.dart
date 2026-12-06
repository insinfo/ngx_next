// AngularDart dialect: whitespace between an inline element and
// `<ng-content>` collapses to one space, as between inline elements
// (ngast's whitespace minimization treats `ng-content` as inline, not as a
// block). ngx removes it, so an icon and the projected label render
// glued together (`<i></i>Label` instead of `<i></i> Label`). Found by the
// e2e pilot of limitless_ui (alerts, currency and date-range inputs).
//
// Known bug of the compat dialect (lib/src/compat).
@Tags(['known-bug'])
library;

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'whitespace_ng_content_test.ngx.dart';

@Component(
  selector: 'icon-label',
  template: '''
<span id="label">
  <i class="icon"></i>
  <ng-content></ng-content>
</span>
''',
)
class IconLabel {}

@Component(
  selector: 'ws-ng-content',
  template: '<icon-label>Label</icon-label>',
  directives: [IconLabel],
)
class WsNgContent {}

void main() {
  test('whitespace next to <ng-content> collapses to one space', () {
    final f = TestBed.createComponent(WsNgContentNgDef)..detectChanges();
    expect(outerHtmlOf(querySelector(f.nativeElement, '#label')!), '<span id="label"><i class="icon"></i> Label</span>');
  });
}
