// The dev-mode check of a binding (checkNoChanges) compares with Angular's
// `devModeEqual`: list-like values are equal when their items are, and two
// non-list objects are always equal. Only a different primitive (or list
// items) is an ExpressionChangedAfterItHasBeenCheckedError. ngx compares by
// identity, so a getter returning a new but equal list throws NG0100 in
// dev builds (Angular's `bindingUpdated`, render3/bindings.ts). Found by the
// e2e pilot of an AngularDart application (a whole page failed in dev mode).
@Tags(['known-bug'])
library;

import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  test('a new but equal list or object is not a dev-mode change', () {
    final fixture = TestBed.createComponent(DmeAppNgDef);
    expect(fixture.detectChanges, returnsNormally);
    expect(textContentOf(fixture.nativeElement), '30');
  });
}
