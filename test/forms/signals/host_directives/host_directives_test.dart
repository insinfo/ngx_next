// Port of the `hostDirectives` cases of angular/packages/forms/signals/test/
// web/{form_field,focus}.spec.ts.
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('a field binds to host directives exposing value and valueChange, under any name', () {
    final fixture = TestBed.createComponent(FormsAppNgDef)..detectChanges();
    final app = fixture.componentInstance;
    expect((app.state()!.state(), app.base()!.value()), ('initial', 'initial'));

    app.state()!.state.set('updated');
    fixture.detectChanges();
    expect((app.f().value(), app.base()!.value()), ('updated', 'updated'));

    app.f().value.set('new');
    fixture.detectChanges();
    expect((app.state()!.state(), app.base()!.value()), ('new', 'new'));
  });

  test('a field binds its state to transitive host directives', () {
    final fixture = TestBed.createComponent(FormsAppNgDef)..detectChanges();
    final app = fixture.componentInstance;
    expect(app.base()!.disabled(), isFalse);
    app.isDisabled.set(true);
    fixture.detectChanges();
    expect(app.base()!.disabled(), isTrue);
  });

  test('a custom control can apply FormField as a host directive', () {
    final fixture = TestBed.createComponent(ComposedAppNgDef)..detectChanges();
    final app = fixture.componentInstance;
    final control = app.control()!;
    expect((control.value(), control.disabled(), control.dirty()), ('initial', false, false));

    app.f().markAsDirty();
    fixture.detectChanges();
    expect((control.disabled(), control.dirty()), (false, true));

    // A disabled field is not dirty.
    app.isDisabled.set(true);
    fixture.detectChanges();
    expect((control.disabled(), control.dirty()), (true, false));

    app.isDisabled.set(false);
    control.value.set('typed');
    fixture.detectChanges();
    expect(app.f().value(), 'typed');

    app.f().focusBoundControl();
    expect(control.focused, 1);
  });
}
