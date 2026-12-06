// An element with a structural directive (`<a *ngIf="..." item>`) is
// projected into the `<ng-content select="[item]">` that matches the
// element's attributes: Angular matches the inline template node with the
// tag name and attributes of its element (`isInlineTemplate` in
// node_selector_matcher.ts). Found by the e2e pilot of limitless_ui
// (breadcrumb items `<a *ngIf liBreadcrumbItem>`).
library;

import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  tearDown(TestBed.resetTestingModule);

  test('an element with a structural directive is projected by its attributes and tag', () {
    final fixture = TestBed.createComponent(PitAppNgDef)..detectChanges();
    String slot(String css) => textContentOf(fixture.debugElement.query(By.css('.direct $css'))!.nativeElement);
    expect(slot('.items'), 'ab');
    expect(slot('.tags'), 'd');
    expect(slot('.rest'), 'c');
  });

  test('a <ng-template> is projected by its own attributes and bindings', () {
    final fixture = TestBed.createComponent(PitAppNgDef)..detectChanges();
    expect(textContentOf(fixture.debugElement.query(By.css('.direct .tmpl'))!.nativeElement), 'e');
  });

  test('a re-projecting <ng-content> is projected by its attributes', () {
    final fixture = TestBed.createComponent(PitAppNgDef)..detectChanges();
    String slot(String css) => textContentOf(fixture.debugElement.query(By.css('pit-relay $css'))!.nativeElement);
    expect(slot('.items'), 'r');
    expect(slot('.rest'), '');
  });
}
