// An element with a structural directive (`<a *ngIf="..." item>`) is
// projected into the `<ng-content select="[item]">` that matches the
// element's attributes: Angular matches the inline template node with the
// tag name and attributes of its element (`isInlineTemplate` in
// node_selector_matcher.ts). ngx projects it into the default slot. Found by
// the e2e pilot of limitless_ui (breadcrumb items `<a *ngIf
// liBreadcrumbItem>`).
@Tags(['known-bug'])
library;

import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  test('an element with a structural directive is projected by its attributes', () {
    final fixture = TestBed.createComponent(PitAppNgDef)..detectChanges();
    String slot(String css) => textContentOf(fixture.debugElement.query(By.css(css))!.nativeElement);
    expect(slot('.items'), 'ab');
    expect(slot('.rest'), 'c');
  });
}
