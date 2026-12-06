// ICU expressions switch cases (also on dart2js, where `~` of a
// non-negative int is a positive 32-bit value: `~0 == 4294967295`). The
// i18n runtime marked a freshly created case as `~caseIndex` and tested it
// with `< 0`, so on dart2js the first update read case 4294967295 (RangeError
// in dev, a TypeError in -O4) and the ICU never rendered or switched. Found by
// the e2e extras app (`dart test -P browser` runs this file in Chrome).
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  String text(ComponentFixture<Object?> f, String id) =>
      textContentOf(f.debugElement.query(By.css('#$id'))!.nativeElement);

  test('an ICU plural renders and switches its cases', () {
    final fixture = TestBed.createComponent(IcuAppNgDef)..detectChanges();
    expect(text(fixture, 'plural'), 'none');
    fixture.componentInstance.count = 1;
    fixture.detectChanges();
    expect(text(fixture, 'plural'), 'one item');
    fixture.componentInstance.count = 3;
    fixture.detectChanges();
    expect(text(fixture, 'plural'), '3 items');
    fixture.componentInstance.count = 4;
    fixture.detectChanges();
    expect(text(fixture, 'plural'), '4 items');
    fixture.componentInstance.count = 0;
    fixture.detectChanges();
    expect(text(fixture, 'plural'), 'none');
  });

  test('an ICU select renders and switches its cases', () {
    final fixture = TestBed.createComponent(IcuAppNgDef)..detectChanges();
    expect(text(fixture, 'select'), 'kind a');
    fixture.componentInstance.kind = 'b';
    fixture.detectChanges();
    expect(text(fixture, 'select'), 'kind b');
    fixture.componentInstance.kind = 'z';
    fixture.detectChanges();
    expect(text(fixture, 'select'), 'other kind');
  });
}
